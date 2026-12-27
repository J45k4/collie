package org.flexscript.collie;

import android.app.*;
import android.content.*;
import android.content.pm.ServiceInfo;
import android.os.*;

/** A foreground notification bound to exactly one approved, in-memory chat turn. */
public final class CollieBrowserService extends Service {
    private static final String CHANNEL = "collie-browser";
    private static final String VIEW = "org.flexscript.collie.VIEW_BROWSER";
    private static final int ID = 5184;
    private static BrowserGrant current;
    private BrowserGrant running;
    private final BroadcastReceiver screen = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) {
            if (running != null && Intent.ACTION_SCREEN_OFF.equals(intent.getAction())) running.pause(true);
        }
    };

    static boolean enabled(Context context) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        NotificationChannel channel = manager.getNotificationChannel(CHANNEL);
        return manager.areNotificationsEnabled() && (channel == null || channel.getImportance()!=NotificationManager.IMPORTANCE_NONE);
    }

    static void start(BrowserGrant grant) {
        Context context = grant.owner.host;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel(CHANNEL,"Browser control",NotificationManager.IMPORTANCE_LOW));
        if (current!=null || !enabled(context)) throw new IllegalStateException("Browser controls unavailable.");
        current = grant;
        context.startForegroundService(new Intent(context,CollieBrowserService.class)
            .setAction("start").putExtra("grant",grant.token));
    }

    static void stop(BrowserGrant grant) {
        if (current!=grant) return;
        current = null;
        Context c = grant.owner.host;
        c.stopService(new Intent(c,CollieBrowserService.class));
    }

    static boolean view(Intent intent) {
        if (intent==null || !VIEW.equals(intent.getAction())) return false;
        if (current!=null && current.token.equals(intent.getStringExtra("grant"))) current.host.showPreview();
        return true;
    }

    static void refresh(BrowserGrant grant) {
        if (current==grant && grant.ready)
            grant.owner.host.getSystemService(NotificationManager.class).notify(ID, notification(grant));
    }

    private static PendingIntent action(BrowserGrant grant,String action) {
        Context c = grant.owner.host;
        int flags = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
        int code = grant.token.hashCode();
        Intent intent = new Intent().setAction(action).putExtra("grant",grant.token);
        if (VIEW.equals(action)) {
            intent.setClass(c,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            return PendingIntent.getActivity(c,code,intent,flags);
        }
        return PendingIntent.getService(c,code,intent.setClass(c,CollieBrowserService.class),flags);
    }

    private static Notification notification(BrowserGrant grant) {
        boolean paused = grant.paused;
        PendingIntent open = action(grant,VIEW);
        Notification.Builder builder = new Notification.Builder(grant.owner.host,CHANNEL)
            .setSmallIcon(R.drawable.collie_browser).setOngoing(true).setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE).setCategory(Notification.CATEGORY_SERVICE)
            .setContentTitle(paused ? "Collie Browser paused" : "Collie is browsing")
            .setContentText(paused ? "Unlock and resume when ready" : "View the page or take over")
            .setContentIntent(open).setDeleteIntent(action(grant,"stop"))
            .addAction(new Notification.Action.Builder(null,"View",open).build())
            .addAction(new Notification.Action.Builder(null,paused?"Resume":"Pause",action(grant,paused?"resume":"pause")).build())
            .addAction(new Notification.Action.Builder(null,"Stop",action(grant,"stop")).build());
        if (Build.VERSION.SDK_INT>=31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        return builder.build();
    }

    @Override public void onCreate() {
        super.onCreate();
        IntentFilter filter = new IntentFilter(Intent.ACTION_SCREEN_OFF);
        if (Build.VERSION.SDK_INT>=33) registerReceiver(screen,filter,Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(screen,filter);
    }

    @Override public int onStartCommand(Intent intent,int flags,int startId) {
        BrowserGrant grant = current;
        if (grant==null) { stopSelf(startId); return START_NOT_STICKY; }
        if (intent==null || !grant.token.equals(intent.getStringExtra("grant"))) return START_NOT_STICKY;
        String action = intent.getAction();
        if ("start".equals(action)) {
            try {
                Notification n = notification(grant);
                if (Build.VERSION.SDK_INT>=34) startForeground(ID,n,ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
                else startForeground(ID,n);
                running = grant;
                grant.host.ready(grant);
            } catch (RuntimeException error) { grant.host.failed(grant,"Android could not start browser controls."); }
        } else if (running==grant) {
            if ("pause".equals(action)) grant.pause(true);
            if ("resume".equals(action)) grant.pause(false);
            if ("stop".equals(action)) grant.host.stop(grant,false);
        }
        return START_NOT_STICKY;
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public void onDestroy() {
        unregisterReceiver(screen);
        if (running!=null && current==running) running.host.failed(running,"Browser controls closed.");
        stopForeground(STOP_FOREGROUND_REMOVE);
        super.onDestroy();
    }
}
