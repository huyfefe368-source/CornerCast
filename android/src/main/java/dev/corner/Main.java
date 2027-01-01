package dev.corner;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.os.Bundle;
import android.provider.Settings;
import android.widget.*;
import java.net.*;
import java.util.*;

public class Main extends Activity {
    static final String code = UUID.randomUUID().toString().replace("-", "");
    LinearLayout page;
    TextView address;
    TextView label(String s, int size) {
        TextView v = new TextView(this);
        v.setTextSize(size);
        v.setText(s);
        v.setPadding(0,24,0,24);
        page.addView(v);
        return v;
    }
    Button button(String name) {
        Button b = new Button(this);
        b.setText(name);
        page.addView(b);
        return b;
    }
    public void onCreate(Bundle state) {
        super.onCreate(state);
        ScrollView scroll = new ScrollView(this);
        page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setPadding(48,100,48,64);
        scroll.addView(page);
        setContentView(scroll);
        label("CornerCast",34);
        Switch remote = new Switch(this);
        remote.setText("Từ xa qua Internet");
        remote.setChecked(true);
        page.addView(remote);
        address = label("",20);
        address.setVisibility(android.view.View.GONE);
        remote.setOnCheckedChangeListener((v,on) -> address.setVisibility(on ? android.view.View.GONE : android.view.View.VISIBLE));
        label("Chọn cùng chế độ trên iPhone và nhập mã bên dưới. Dừng nhận trước khi đổi chế độ.",16);
        label(code,19).setTextIsSelectable(true);
        button("Sao chép mã").setOnClickListener(v -> getSystemService(ClipboardManager.class)
            .setPrimaryClip(ClipData.newPlainText("CornerCast",code)));
        Intent receiver = new Intent(this,Receiver.class);
        button("Bật cửa sổ nổi").setOnClickListener(v -> {
            if (!Settings.canDrawOverlays(this)) {
                startActivity(new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:"+getPackageName())));
            } else startForegroundService(receiver.putExtra("remote",remote.isChecked()));
        });
        button("Dừng nhận").setOnClickListener(v -> stopService(receiver));
        label("Sau khi cấp quyền, quay lại và nhấn bật lần nữa. Kéo thanh trên để di chuyển, kéo ↘ để đổi kích thước.",16);
    }
    public void onResume() {
        super.onResume();
        String s = "IPv4";
        try {
            for (NetworkInterface n : Collections.list(NetworkInterface.getNetworkInterfaces()))
                for (InetAddress a : Collections.list(n.getInetAddresses()))
                    if (a instanceof Inet4Address && a.isSiteLocalAddress())
                        s += "\n"+n.getName()+"   "+a.getHostAddress();
        } catch (SocketException ignored) {}
        address.setText(s);
    }
}
