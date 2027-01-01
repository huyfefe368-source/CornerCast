package dev.corner;

import android.media.*;
import android.os.*;
import android.view.*;
import java.nio.ByteBuffer;
import java.io.IOException;

final class Video implements SurfaceHolder.Callback {
    private Surface surface;
    private MediaCodec decoder;
    private int width,height;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();

    @Override public synchronized void surfaceCreated(SurfaceHolder h) { surface=h.getSurface(); }
    @Override public void surfaceChanged(SurfaceHolder h,int format,int w,int hgt) {}
    @Override public synchronized void surfaceDestroyed(SurfaceHolder h) {
        surface=null;
        reset();
    }

    synchronized void reset() {
        handler.removeCallbacksAndMessages(null);
        if (decoder!=null) decoder.release();
        decoder=null;
    }

    private static int next(byte[] b,int start) {
        for (int i=start;i+4<b.length;i++)
            if (b[i]==0 && b[i+1]==0 && b[i+2]==0 && b[i+3]==1) return i;
        return -1;
    }

    synchronized boolean submit(byte[] b,int w,int h) throws IOException {
        if (surface==null || !surface.isValid()) return false;
        int start=5;
        if (decoder==null || w!=width || h!=height) {
            if (b[0]!=1) return false;
            reset();
            int pps=next(b,9);
            if (pps<0) return false;
            start=next(b,pps+4);
            if (start<0) return false;
            MediaFormat fmt=MediaFormat.createVideoFormat("video/avc",w,h);
            fmt.setByteBuffer("csd-0",ByteBuffer.wrap(b,5,pps-5).slice());
            fmt.setByteBuffer("csd-1",ByteBuffer.wrap(b,pps,start-pps).slice());
            fmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE,750000);
            decoder=MediaCodec.createDecoderByType("video/avc");
            if (Build.VERSION.SDK_INT>=30 && decoder.getCodecInfo().getCapabilitiesForType("video/avc")
                    .isFeatureSupported(MediaCodecInfo.CodecCapabilities.FEATURE_LowLatency))
                fmt.setInteger(MediaFormat.KEY_LOW_LATENCY,1);
            decoder.configure(fmt,surface,null,0);
            decoder.start();
            width=w;
            height=h;
            handler.post(this::drain);
        }
        int idx=decoder.dequeueInputBuffer(5000);
        if (idx<0) { reset(); return false; }
        decoder.getInputBuffer(idx).put(b,start,b.length-start);
        decoder.queueInputBuffer(idx,0,b.length-start,System.nanoTime()/1000,0);
        return true;
    }

    private synchronized void drain() {
        if (decoder==null) return;
        try {
            int last=-1;
            while (true) {
                int i=decoder.dequeueOutputBuffer(info,0);
                if (i==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) continue;
                if (i<0) break;
                if (last>=0) decoder.releaseOutputBuffer(last,false);
                last=i;
            }
            if (last>=0) decoder.releaseOutputBuffer(last,true);
            handler.postDelayed(this::drain,5);
        } catch (IllegalStateException e) { reset(); }
    }
}
