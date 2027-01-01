package dev.corner;

import android.app.*;
import okhttp3.*;
import okio.ByteString;
import java.security.MessageDigest;
import java.util.concurrent.TimeUnit;
import android.content.Intent;
import android.graphics.*;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.net.*;
import java.util.concurrent.atomic.AtomicBoolean;
import javax.crypto.Cipher;
import javax.crypto.spec.*;

public class Receiver extends Service {
    private WindowManager wm;
    private WindowManager.LayoutParams params;
    private LinearLayout panel;
    private TextView title;
    private ImageView image;
    private volatile boolean stopped;
    private volatile ServerSocket server;
    private volatile Socket client;
    private float ratio = 0.65f;
    private final AtomicBoolean pending = new AtomicBoolean();

    public IBinder onBind(Intent intent) { return null; }
    private boolean started;
    private volatile WebSocket ws;
    private final Video video = new Video();
    private SurfaceView screen;
    private OkHttpClient http;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final byte[] key = new byte[16];

    public int onStartCommand(Intent intent,int flags,int id) {
        if (!started) {
            started = true;
            String code=intent.getStringExtra("code");
            if (code==null || code.isEmpty()) { stopSelf(); return START_NOT_STICKY; }
            try {
                PBEKeySpec spec=new PBEKeySpec(java.text.Normalizer.normalize(code,java.text.Normalizer.Form.NFC).toCharArray(),
                    "CornerCast/v3".getBytes(java.nio.charset.StandardCharsets.UTF_8),100000,128);
                byte[] raw=javax.crypto.SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded();
                System.arraycopy(raw,0,key,0,16);
                spec.clearPassword();
            } catch (Exception e) { title.setText("Lỗi mã"); return START_NOT_STICKY; }
            if (intent.getBooleanExtra("remote",true)) {
                panel.removeView(image);
                screen=new SurfaceView(this);
                screen.getHolder().addCallback(video);
                panel.addView(screen,-1,-1);
                http = new OkHttpClient.Builder().pingInterval(15,TimeUnit.SECONDS).build();
                connect();
            } else new Thread(this::listen).start();
        }
        return START_NOT_STICKY;
    }
    private int dp(int n) { return Math.round(n*getResources().getDisplayMetrics().density); }

    public void onCreate() {
        super.onCreate();
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel("cast","CornerCast",NotificationManager.IMPORTANCE_LOW));
        startForeground(1,new Notification.Builder(this,"cast")
            .setContentTitle("CornerCast đang nhận hình")
            .setSmallIcon(android.R.drawable.ic_menu_view).build());
        wm = getSystemService(WindowManager.class);
        params = new WindowManager.LayoutParams(dp(260),dp(210),
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,PixelFormat.TRANSLUCENT);
        params.gravity = Gravity.TOP | Gravity.LEFT;
        params.y = dp(100);
        panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setBackgroundColor(0xff101b2b);
        LinearLayout bar = new LinearLayout(this);
        panel.addView(bar,-1,dp(40));
        title = new TextView(this);
        title.setGravity(Gravity.CENTER);
        title.setTextColor(Color.WHITE);
        title.setText("Chờ iPhone");
        bar.addView(title,new LinearLayout.LayoutParams(0,-1,1));
        drag(title,false);
        TextView handle = control(bar,"↘");
        drag(handle,true);
        control(bar,"×").setOnClickListener(v -> stopSelf());
        image = new ImageView(this);
        image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        panel.addView(image,-1,-1);
        wm.addView(panel,params);
    }

    private TextView control(LinearLayout bar,String text) {
        TextView v = new TextView(this);
        v.setText(text);
        v.setTextColor(0xff63edd1);
        v.setTextSize(22);
        v.setGravity(Gravity.CENTER);
        bar.addView(v,dp(40),-1);
        return v;
    }

    private void layout() {
        android.util.DisplayMetrics m = getResources().getDisplayMetrics();
        params.width = Math.min(m.widthPixels,Math.max(dp(156),params.width));
        params.height = Math.min(m.heightPixels-dp(56),dp(40)+Math.max(dp(48),Math.round(params.width*ratio)));
        params.x = Math.max(0,Math.min(params.x,m.widthPixels-params.width));
        params.y = Math.max(0,Math.min(params.y,m.heightPixels-params.height-dp(56)));
        wm.updateViewLayout(panel,params);
    }

    private void drag(View view,boolean resize) {
        view.setOnTouchListener(new View.OnTouchListener() {
            float x,y;
            int left,top,width;
            public boolean onTouch(View v,MotionEvent e) {
                if (e.getAction()==MotionEvent.ACTION_DOWN) {
                    x=e.getRawX(); y=e.getRawY();
                    left=params.x; top=params.y; width=params.width;
                } else if (e.getAction()==MotionEvent.ACTION_MOVE) {
                    int dx=Math.round(e.getRawX()-x);
                    if (resize) params.width=width+dx;
                    else {
                        params.x=left+dx;
                        params.y=top+Math.round(e.getRawY()-y);
                    }
                    layout();
                }
                return true;
            }
        });
    }

    private void show(Cipher cipher, byte[] packet) throws Exception {
        int n = packet.length;
        cipher.init(Cipher.DECRYPT_MODE,new SecretKeySpec(key,"AES"),new GCMParameterSpec(128,packet,0,12));
        byte[] jpg=cipher.doFinal(packet,12,n-12);
        if (!pending.compareAndSet(false,true)) return;
        Bitmap frame=BitmapFactory.decodeByteArray(jpg,0,jpg.length);
        image.post(() -> {
            pending.set(false);
            if (stopped || frame==null) return;
            float r=(float)frame.getHeight()/frame.getWidth();
            if (ratio!=r) { ratio=r; layout(); }
            title.setText("● Trực tiếp");
            image.setImageBitmap(frame);
        });
    }

    private void connect() {
        if (stopped) return;
        title.setText("Đang kết nối");
        Request request = new Request.Builder().url("wss://125-253-114-239.sslip.io/cornercast/v1").build();
        ws = http.newWebSocket(request,new WebSocketListener() {
            private Cipher cipher;
            @Override public void onOpen(WebSocket socket, Response response) {
                try {
                    cipher=Cipher.getInstance("AES/GCM/NoPadding");
                    byte[] hello=new byte[33];
                    System.arraycopy(MessageDigest.getInstance("SHA-256").digest(key),0,hello,1,32);
                    socket.send(ByteString.of(hello));
                } catch (Exception e) { socket.cancel(); }
            }
            @Override public void onMessage(WebSocket socket, ByteString data) {
                if (data.size()==1) {
                    handler.post(() -> {
                        if (socket!=ws || stopped) return;
                        title.setText("Chờ iPhone");
                        video.reset();
                    });
                    return;
                }
                if (data.size()<29 || data.size()>3000000) { socket.cancel(); return; }
                if (socket!=ws || stopped) return;
                try {
                    byte[] packet=data.toByteArray();
                    cipher.init(Cipher.DECRYPT_MODE,new SecretKeySpec(key,"AES"),new GCMParameterSpec(128,packet,0,12));
                    byte[] frame=cipher.doFinal(packet,12,packet.length-12);
                    int w=((frame[1]&255)<<8)|(frame[2]&255);
                    int h=((frame[3]&255)<<8)|(frame[4]&255);
                    if (w<64 || h<64 || w>1280 || h>1280) throw new IOException();
                    boolean queued=video.submit(frame,w,h);
                    socket.send(ByteString.of(packet,0,12));
                    if (queued) handler.post(() -> {
                        if (socket!=ws || stopped) return;
                        float r=(float)h/w;
                        if (ratio!=r) { ratio=r; layout(); }
                        if (!"● Trực tiếp".contentEquals(title.getText())) title.setText("● Trực tiếp");
                    });
                }
                catch (Exception e) { socket.cancel(); }
            }
            private void retry(WebSocket socket) {
                handler.post(() -> {
                    if (socket!=ws || stopped) return;
                    ws=null;
                    video.reset();
                    title.setText("Thử lại…");
                    handler.postDelayed(Receiver.this::connect,2500);
                });
            }
            @Override public void onClosing(WebSocket socket,int code,String reason) {
                socket.close(1000,null);
                retry(socket);
            }
            @Override public void onFailure(WebSocket socket,Throwable t,Response response) { retry(socket); }
        });
    }

    private void listen() {
        try (ServerSocket listener = new ServerSocket(49170)) {
            server=listener;
            while (!stopped) {
                try (Socket s=listener.accept()) {
                    client=s;
                    s.setSoTimeout(15000);
                    DataInputStream in = new DataInputStream(new BufferedInputStream(s.getInputStream()));
                    Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
                    while (!stopped) {
                        int n=in.readInt();
                        if (n<29 || n>3000000) break;
                        byte[] packet=new byte[n];
                        in.readFully(packet);
                        show(cipher,packet);
                    }
                } catch (Exception ignored) {
                    if (listener.isClosed()) break;
                }
                image.post(() -> {
                    title.setText("Chờ iPhone");
                    image.setImageDrawable(null);
                });
            }
        } catch (IOException e) {
            title.post(() -> title.setText("Lỗi cổng 49170"));
        }
    }

    public void onDestroy() {
        stopped=true;
        video.reset();
        handler.removeCallbacksAndMessages(null);
        if (ws!=null) ws.cancel();
        if (http!=null) http.connectionPool().evictAll();
        try { if (server!=null) server.close(); } catch (IOException ignored) {}
        try { if (client!=null) client.close(); } catch (IOException ignored) {}
        wm.removeView(panel);
        super.onDestroy();
    }
}
