package dev.corner;

import android.app.*;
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
    public int onStartCommand(Intent i,int flags,int id) { return START_NOT_STICKY; }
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
        new Thread(this::listen).start();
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

    private void listen() {
        byte[] key = new byte[16];
        for (int i=0;i<16;i++)
            key[i]=(byte)Integer.parseInt(Main.code.substring(i*2,i*2+2),16);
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
                        cipher.init(Cipher.DECRYPT_MODE,new SecretKeySpec(key,"AES"),new GCMParameterSpec(128,packet,0,12));
                        byte[] jpg=cipher.doFinal(packet,12,n-12);
                        if (!pending.compareAndSet(false,true)) continue;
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
        try { if (server!=null) server.close(); } catch (IOException ignored) {}
        try { if (client!=null) client.close(); } catch (IOException ignored) {}
        wm.removeView(panel);
        super.onDestroy();
    }
}
