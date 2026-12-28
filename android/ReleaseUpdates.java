package org.flexscript.collie;

import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInstaller;
import android.net.ConnectivityManager;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import java.io.OutputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONObject;

/** One download per process. Keep no Activity reference while Collie is hidden. */
public final class ReleaseUpdates {
    private static ReleaseUpdates instance;
    static ReleaseUpdates get(Context context) {
        if (instance == null) instance = new ReleaseUpdates(context.getApplicationContext());
        return instance;
    }

    private final Context app;
    private final SharedPreferences prefs;
    private final ReleasePackage file;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final Runnable daily = () -> check(false);
    private MainActivity window;
    private JSONObject ready;
    private String phase = "checking", detail = "";
    private int received, downloadSize;
    private long next;
    private boolean working, waitingForGrant;
    private int session = -1;

    private ReleaseUpdates(Context app) {
        this.app = app;
        prefs = app.getSharedPreferences("release-updates", Context.MODE_PRIVATE);
        file = new ReleasePackage(app);
    }
    private boolean enabled() { return prefs.getBoolean("enabled",true); }
    private boolean visible() {
        return window != null && window.hardwareResumed && !window.platformClosed() && !window.selfUi.usingCustomUi();
    }
    void resume(MainActivity activity) {
        window = activity;
        publish();
        if (waitingForGrant) {
            waitingForGrant = false;
            if (app.getPackageManager().canRequestPackageInstalls()) install();
            else if (visible()) window.showNotice("Install permission was not granted. The update is still in the menu.");
        }
        schedule();
    }
    void pause(MainActivity activity) {
        if (window == activity) { window = null; main.removeCallbacks(daily); }
    }
    private void schedule() {
        main.removeCallbacks(daily);
        if (visible() && !working && !"private".equals(phase) && (enabled() || next == 0))
            main.postDelayed(daily, Math.max(1000L, next - System.currentTimeMillis()));
    }

    private void publish() {
        if (!visible()) return;
        try {
            JSONObject data = new JSONObject().put("phase",phase).put("enabled",enabled()).put("detail",detail);
            if ("downloading".equals(phase)) data.put("received",received).put("size",downloadSize);
            if (ready != null && "ready".equals(phase))
                data.put("version",ready.getString("version"))
                    .put("later",ready.getString("sha256").equals(prefs.getString("later","")));
            window.releaseStatus(data);
        } catch (org.json.JSONException invalid) { throw new IllegalStateException(invalid); }
    }
    private void progress(String value) { phase = value; detail = ""; publish(); }
    private void finish(JSONObject offer, String status, String message, long retryAt) {
        main.post(() -> {
            next = retryAt;
            working = false;
            ready = offer;
            phase = offer != null ? "ready" : status;
            detail = message;
            publish();
            schedule();
        });
    }
    private boolean unmetered() {
        ConnectivityManager manager = app.getSystemService(ConnectivityManager.class);
        return manager != null && manager.getActiveNetwork() != null && !manager.isActiveNetworkMetered();
    }
    private void check(boolean manual) {
        if (!visible() || working || "private".equals(phase)) return;
        working = true;
        progress("checking");
        io.execute(() -> {
            long now = System.currentTimeMillis();
            long retry = 3600000L;
            JSONObject cached = null;
            try {
                if (!file.compatible()) { file.clear(); finish(null,"private","",0); return; }
                cached = file.restore();
                long last = prefs.getLong("last",0);
                boolean failed = prefs.getBoolean("failed",false);
                boolean current = prefs.getBoolean("current",false);
                if (cached == null && !current && !failed) last = 0;
                JSONObject policy = MainActivity.stockUiCall(new JSONObject().put("action","release_policy")
                    .put("now",now).put("last",last).put("failed",failed));
                long interval = policy.getLong("interval");
                retry = policy.getLong("retry");
                long delay = policy.getLong("delay");
                if (!manual && (!enabled() || delay > 0)) {
                    finish(cached, current && enabled() ? "current" : failed ? "error" : "idle", "", now+delay);
                    return;
                }
                if (!manual && !unmetered()) {
                    finish(cached,"idle","",now+900000L);
                    return;
                }
                String metadata = ReleasePackage.latest(policy.getString("url"));
                JSONObject offer = ReleasePackage.select(metadata);
                if ("current".equals(offer.optString("phase"))) {
                    file.clear();
                    cached = null;
                } else {
                    if (!"available".equals(offer.optString("phase"))) throw new java.io.IOException();
                    if (cached == null || !cached.getString("sha256").equals(offer.getString("sha256")) ||
                            !cached.getString("version").equals(offer.getString("version"))) {
                        int size = offer.getInt("size");
                        main.post(() -> {
                            downloadSize = size;
                            received = 0;
                            progress("downloading");
                        });
                        try {
                            file.download(metadata,offer, bytes -> main.post(() -> {
                                received = bytes;
                                publish();
                            }));
                        } catch (Exception failedDownload) {
                            // A storage error can occur between replacing the APK and its receipt.
                            if (cached != null) cached = file.restore();
                            throw failedDownload;
                        }
                        cached = offer;
                    }
                }
                prefs.edit().putLong("last",now).putBoolean("failed",false).putBoolean("current",cached == null).apply();
                finish(cached,"current","",now+interval);
            } catch (Exception failed) {
                prefs.edit().putLong("last",now).putBoolean("failed",true).putBoolean("current",false).apply();
                String message = cached == null ? "Couldn’t download and verify the update. Check your connection and try again."
                    : "Couldn’t refresh GitHub. The previously verified update is still available.";
                finish(cached,"error",message,now+retry);
            }
        });
    }

    void event(MainActivity activity, JSONObject event, JSONObject command) {
        String kind = command.optString("kind");
        if (window != activity || !visible() || working || "private".equals(phase) ||
            event == null || !"click".equals(event.optString("type")) || !kind.equals(event.optString("action"))) return;
        if ("release_check".equals(kind)) { check(true); return; }
        if ("release_toggle".equals(kind)) {
            prefs.edit().putBoolean("enabled",!enabled()).apply();
            next = System.currentTimeMillis();
            publish(); schedule(); return;
        }
        if (ready == null || !"ready".equals(phase) || !ready.optString("version").equals(command.optString("version"))) return;
        if ("release_later".equals(kind)) {
            prefs.edit().putString("later",ready.optString("sha256")).apply();
            publish();
        } else if ("release_install".equals(kind) &&
                   ("release-install-"+ready.optString("version")).equals(event.optString("key"))) install();
    }

    private void install() {
        if (!visible() || ready == null || working || !window.prepareReleaseInstall()) return;
        if (!app.getPackageManager().canRequestPackageInstalls()) {
            waitingForGrant = true;
            try {
                window.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:"+app.getPackageName())));
            } catch (RuntimeException unavailable) {
                waitingForGrant = false;
                window.showNotice("Allow Collie to install apps in Android settings, then try again.");
            }
            return;
        }
        working = true;
        progress("installing");
        JSONObject offer = ready;
        io.execute(() -> {
            int id = -1;
            try {
                PackageInstaller installer = app.getPackageManager().getPackageInstaller();
                PackageInstaller.SessionParams params = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
                params.setAppPackageName(app.getPackageName());
                if (Build.VERSION.SDK_INT >= 31) params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED);
                int size = offer.getInt("size");
                params.setSize(size);
                id = installer.createSession(params);
                try (PackageInstaller.Session target = installer.openSession(id);
                     OutputStream output = target.openWrite("base.apk",0,size)) {
                    file.copyVerified(offer,output);
                    target.fsync(output);
                }
                final int staged = id;
                main.post(() -> confirm(staged));
            } catch (Exception failure) {
                abandon(id);
                finish(null,"error","The update couldn’t be prepared. Check again in the menu.",System.currentTimeMillis()+3600000L);
                main.post(() -> { if (visible()) window.showNotice(detail); });
            }
        });
    }
    private void abandon(int id) {
        if (id >= 0) try { app.getPackageManager().getPackageInstaller().abandonSession(id); }
        catch (RuntimeException ignored) { }
    }
    private void confirm(int id) {
        if (visible() && window.prepareReleaseInstall()) {
            try (PackageInstaller.Session target = app.getPackageManager().getPackageInstaller().openSession(id)) {
                Intent callback = new Intent(app, Result.class).setAction(app.getPackageName()+".UPDATE_RESULT");
                int flags = PendingIntent.FLAG_UPDATE_CURRENT;
                if (Build.VERSION.SDK_INT >= 31) flags |= PendingIntent.FLAG_MUTABLE;
                session = id;
                target.commit(PendingIntent.getBroadcast(app,id,callback,flags).getIntentSender());
                return;
            } catch (Exception ignored) { }
        }
        abandon(id);
        retry("Reopen the menu to try installing again.");
    }
    private void retry(String message) {
        session = -1;
        working = false;
        phase = "ready";
        detail = message;
        publish(); schedule();
    }
    private void result(Intent intent) {
        if (session < 0 || session != intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID,-1)) return;
        int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS,PackageInstaller.STATUS_FAILURE);
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            Intent prompt = intent.getParcelableExtra(Intent.EXTRA_INTENT);
            if (prompt != null && visible() && window.prepareReleaseInstall()) {
                try { window.startActivity(prompt); return; }
                catch (RuntimeException ignored) { }
            }
            abandon(session);
        }
        if (status == PackageInstaller.STATUS_SUCCESS) {
            session = -1;
            ready = null;
            working = false;
            progress("current");
        } else retry("Installation didn’t finish. You can try again.");
    }
    public static final class Result extends BroadcastReceiver {
        @Override public void onReceive(Context context, Intent intent) {
            if (instance != null && intent != null) instance.result(intent);
        }
    }
}
