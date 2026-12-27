package org.flexscript.collie;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.io.IOException;
import java.util.concurrent.*;

/** The app-private profile is human-only until this native per-turn confirmation succeeds. */
final class LocalBrowser {
    static final int NOTIFICATIONS = 187;
    final MainActivity activity;
    final BrowserPanel panel;
    private final Handler main = new Handler(Looper.getMainLooper());
    private volatile BrowserGrant grant;
    private PlatformTask asking;
    private CompletableFuture<Void> answer;
    private AlertDialog prompt;
    private boolean reserved, addedSecure, waitingForPermission, approved;
    BrowserDisplay display;
    BrowserPage page;
    private volatile boolean manual;

    LocalBrowser(MainActivity activity, LinearLayout shell, FrameLayout stage) {
        this.activity=activity;
        panel=new BrowserPanel(this,shell,stage);
    }

    boolean manual() { return manual; }
    boolean busy() { return asking!=null || grant!=null || manual; }
    boolean visible() { return panel.visible(); }

    private boolean reserve() {
        if (reserved || !HardwareAccessibility.enterExclusive()) return false;
        reserved=true;
        return true;
    }

    private void release() {
        if (reserved) HardwareAccessibility.leaveExclusive();
        reserved=false;
    }

    private boolean mayApprove(PlatformTask task) {
        return !task.cancelled && !task.closed && activity.phoneTurn(task.root)==task.phone &&
            !task.phone.requested() && !activity.selfUi.usingCustomUi() && activity.hardwareResumed &&
            !activity.miniApps.isRunning() && !manual && !activity.isFinishing();
    }

    // Called off the main thread by the stock app_open bridge only.
    void request(PlatformTask task) throws Exception {
        if (task.browserGrant!=null && task.browserGrant.active()) return;
        if (task.browserAttempted || task.phone.requested()) throw new IOException("Browser access unavailable for this turn.");
        task.browserAttempted=true;
        CompletableFuture<Void> result=new CompletableFuture<>();
        main.post(() -> {
            if (result.isDone() || busy() || !mayApprove(task) || !reserve()) {
                result.completeExceptionally(new IOException("Bring the main chat forward and end any other control session."));
                return;
            }
            asking=task;
            answer=result;
            prompt=new AlertDialog.Builder(activity)
                .setTitle("Let Collie use your browser?")
                .setMessage("For this chat turn, Collie can browse with your saved logins, even while you use other apps.\n\n"
                    +"Page screenshots go to the model. The final view can be saved in chat. Your other apps stay private.\n\n"
                    +"Use the notification to pause, take over or stop. Access ends after 5 minutes at most.")
                .setNegativeButton("Don’t allow",(d,b) -> deny())
                .setPositiveButton("Allow this turn",(d,b) -> approve(task))
                .setOnCancelListener(d -> deny()).show();
            prompt.getButton(AlertDialog.BUTTON_POSITIVE).setFilterTouchesWhenObscured(true);
        });
        long end=SystemClock.elapsedRealtime()+120000;
        try {
            for (;;) {
                task.check();
                if (SystemClock.elapsedRealtime()>end) throw new IOException("Browser approval timed out.");
                try { result.get(200,TimeUnit.MILLISECONDS); return; }
                catch (TimeoutException pending) { /* allow cancellation while the dialog is open */ }
                catch (ExecutionException failed) { throw new IOException(failed.getCause().getMessage()); }
            }
        } finally {
            result.cancel(false);
            main.post(() -> { if (answer==result) deny(); });
        }
    }

    private void approve(PlatformTask task) {
        if (asking!=task || !mayApprove(task) || answer.isDone()) { deny(); return; }
        approved=true;
        if (Build.VERSION.SDK_INT>=33 && activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) {
            waitingForPermission=true;
            activity.requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},NOTIFICATIONS);
            return;
        }
        begin();
    }

    void notificationResult() {
        if (!waitingForPermission) return;
        waitingForPermission=false;
        if (!CollieBrowserService.enabled(activity)) { refuse("Enable Collie notifications to show Pause and Stop."); return; }
        // Android can deliver the permission result before Activity.onResume.
        if (activity.hardwareResumed) begin();
    }

    private void begin() {
        if (asking==null || grant!=null || !approved || waitingForPermission) return;
        if (!mayApprove(asking) || answer.isDone()) { deny(); return; }
        if (!CollieBrowserService.enabled(activity)) { refuse("Enable Collie browser notifications first."); return; }
        grant=new BrowserGrant(this,asking);
        BrowserGrant target=grant;
        if (!target.unlocked()) { deny(); return; }
        try {
            // A new tab never shares the previous human tab's location or back stack.
            Context context=activity.getApplicationContext();
            display=new BrowserDisplay();
            page=new BrowserPage(this,context);
            display.open(context,page,() -> failed(target,"Private browser display closed."));
            CollieBrowserService.start(target);
        } catch (Exception error) {
            android.util.Log.w("Collie","Private browser startup failed",error);
            failed(target,"The private browser could not start on this device.");
        }
    }

    void ready(BrowserGrant target) {
        if (target!=grant || asking==null || answer.isDone() || target.owner.cancelled ||
                !target.unlocked() || !CollieBrowserService.enabled(activity)) { failed(target,"Browser access cancelled."); return; }
        asking.browserGrant=target;
        target.ready=true;
        panel.preview(target);
        CompletableFuture<Void> result=answer;
        resetRequest();
        result.complete(null);
        main.postDelayed(new Runnable() {
            @Override public void run() {
                if (target!=grant) return;
                if (!target.active() || !CollieBrowserService.enabled(activity)) {
                    failed(target,"Browser access ended.");
                    return;
                }
                if (!target.unlocked()) target.pause(true);
                main.postDelayed(this,1000);
            }
        },1000);
    }

    private void resetRequest() {
        if (prompt!=null) prompt.dismiss();
        prompt=null;
        asking=null;
        answer=null;
        waitingForPermission=false;
        approved=false;
    }

    private void deny() { refuse("The user did not grant browser access. Do not retry or use another display."); }
    private void refuse(String message) {
        if (answer==null) return;
        CompletableFuture<Void> result=answer;
        resetRequest();
        cleanup(false,false);
        result.completeExceptionally(new IOException(message));
    }

    void failed(BrowserGrant target,String message) {
        if (target==null || target!=grant) return;
        if (answer!=null) { refuse(message); return; }
        stop(target,false);
        if (!activity.platformClosed()) activity.showNotice(message);
    }

    void pauseChanged(BrowserGrant target) {
        if (grant!=target) return;
        display.cancelGesture();
        if (target.paused) page.web.onPause(); else page.web.onResume();
        panel.status(target);
        CollieBrowserService.refresh(target);
    }

    void togglePause() {
        if (grant!=null) grant.pause(!grant.paused);
    }

    void stop(BrowserGrant target,boolean takeOver) {
        if (target==null || target!=grant) return;
        cleanup(takeOver,false);
        activity.cancelBrowserTurn(target.owner);
    }

    void stop(boolean takeOver) { stop(grant,takeOver); }

    void finish(PlatformTask task) {
        BrowserGrant target=task.browserGrant;
        if (target!=null) target.revoke();
        activity.runOnUiThread(() -> {
            if (task==asking) deny();
            else if (target!=null && target==grant) cleanup(panel.inspecting() && !task.cancelled,false);
        });
    }

    void permissionChanged() {
        if (asking!=null) deny();
        else if (grant!=null) stop(false);
    }

    void openManual() {
        if (grant!=null && grant.ready) { showPreview(); return; }
        if (busy() || !activity.hardwareResumed || !reserve()) {
            activity.showNotice("End the other control session first.");
            return;
        }
        try {
            page=new BrowserPage(this,activity);
            handoff();
        } catch (RuntimeException error) {
            cleanup(false,false);
            activity.showNotice("Android WebView is unavailable.");
        }
    }

    private void handoff() {
        manual=true;
        Window w=activity.getWindow();
        addedSecure=(w.getAttributes().flags & WindowManager.LayoutParams.FLAG_SECURE)==0;
        if (addedSecure) w.addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        panel.manual(page);
        if (!activity.hardwareResumed) page.web.onPause();
    }

    void showPreview() {
        if (grant==null || !grant.active()) return;
        panel.preview(grant);
        panel.expand();
    }

    boolean back() {
        if (!visible()) return false;
        if (!manual) panel.collapse(grant);
        else if (page.web.canGoBack()) page.web.goBack();
        else closeManual();
        return true;
    }

    void closeManual() { if (manual) cleanup(false,false); }

    void pageChanged(BrowserPage tab) {
        if (tab!=page) return;
        if (display!=null) display.update();
        if (manual) panel.address(tab);
    }

    void rendererLost(BrowserPage tab) {
        if (tab!=page) return;
        BrowserGrant target=grant;
        cleanup(false,true);
        if (answer!=null) refuse("Browser renderer stopped.");
        if (target!=null && target.ready) activity.cancelBrowserTurn(target.owner);
        activity.showNotice("Browser renderer stopped. Reopen Browser to continue.");
    }

    void resumed() {
        if (approved && !waitingForPermission && grant==null) begin();
        if (manual) page.web.onResume();
        else if (grant!=null && visible()) panel.watch();
    }

    void hidden() {
        panel.unwatch();
        if (manual) page.web.onPause();
    }

    private void cleanup(boolean retain,boolean crashed) {
        BrowserGrant target=grant;
        grant=null;
        if (target!=null) {
            target.revoke();
            CollieBrowserService.stop(target);
        }
        panel.clear();
        if (display!=null) { display.close(); display=null; }
        if (retain && page!=null && !crashed) { handoff(); return; }
        if (page!=null) { page.destroy(crashed); page=null; }
        if (addedSecure) activity.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
        addedSecure=false;
        manual=false;
        release();
    }

    void close() {
        if (answer!=null) deny();
        cleanup(false,false);
        main.removeCallbacksAndMessages(null);
    }
}
