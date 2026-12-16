package org.flexscript.collie;

import android.content.Intent;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.widget.Button;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Foreground only. The chat and any custom UI receive no approval metadata. */
final class ApprovalWatcher {
    final Button banner;
    private final ApprovalPairing pairing;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private volatile long generation;
    private volatile ApprovalClient client;
    private final Runnable refresh = this::poll;
    private int delay;

    ApprovalWatcher(MainActivity host) {
        pairing = new ApprovalPairing(host);
        banner = new Button(host);
        banner.setText("Desktop approval requested  ·  Review");
        banner.setAllCaps(false);
        banner.setTextColor(0xff10151a);
        banner.setBackgroundColor(0xffe5c889);
        banner.setVisibility(View.GONE);
        banner.setSaveEnabled(false);
        banner.setFilterTouchesWhenObscured(true);
        banner.setOnClickListener(v -> host.startActivity(new Intent(host, DesktopApprovals.class)));
    }

    void resume() {
        delay = 5000;
        poll();
    }

    private void poll() {
        long version = ++generation;
        io.execute(() -> {
            boolean pending = false;
            boolean reached = false;
            try {
                ApprovalClient target = client;
                if (target == null) {
                    target = pairing.load();
                    if (target == null) return; // Unpaired. No network or recurring work.
                    if (version != generation) { target.destroy(); return; }
                    client = target;
                }
                if (version != generation) return;
                ApprovalClient.State s = target.exchange(ApprovalClient.request(ApprovalClient.POLL, 0, null));
                pending = s.phase == ApprovalClient.REVIEW ||
                        (s.phase == ApprovalClient.PASSWORD && s.owner == ApprovalClient.PHONE);
                reached = true;
            } catch (Exception ignored) {
                // A disconnected tunnel must never interrupt the local chat.
            }
            boolean visible = pending, online = reached;
            main.post(() -> {
                if (version != generation) return;
                banner.setVisibility(visible ? View.VISIBLE : View.GONE);
                delay = online ? 5000 : Math.min(delay * 2, 60000);
                main.postDelayed(refresh, delay);
            });
        });
    }

    void pause() {
        generation++;
        main.removeCallbacks(refresh);
        banner.setVisibility(View.GONE);
        ApprovalClient target = client;
        if (target != null) target.disconnect();
        io.execute(() -> {
            if (client != null) client.destroy();
            client = null;
        });
    }
    void close() { io.shutdown(); }
}
