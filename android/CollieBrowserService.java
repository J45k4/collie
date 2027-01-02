package org.flexscript.collie;

import android.app.*;
import android.content.*;
import android.content.pm.ServiceInfo;
import android.os.*;

/** One foreground service. Each notification controls only its original grant. */
public final class CollieBrowserService extends Service {
    private static final String CHANNEL = "collie-browser";
    private static final String VIEW = "org.flexscript.collie.VIEW_BROWSER";
    private static final int ID = 5184;
    // All service and grant lifecycle calls run on Android's main looper.
    private static final java.util.Map<String,BrowserGrant> grants=new java.util.LinkedHashMap<>();
    private static CollieBrowserService service;
    private BrowserGrant foreground;
    private static int id(BrowserGrant g) { return ID+g.host.slot-1; }
    // A notification failure can revoke a grant while updating its siblings.
    private static BrowserGrant[] snapshot() { return grants.values().toArray(new BrowserGrant[0]); }
    private final BroadcastReceiver screen = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) {
            if (Intent.ACTION_SCREEN_OFF.equals(intent.getAction()))
                for (BrowserGrant grant:snapshot()) grant.pause(true);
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
        if (!enabled(context)) throw new IllegalStateException("Browser controls unavailable.");
        for (BrowserGrant other:grants.values())
            if (other.host.slot==grant.host.slot) throw new IllegalStateException("Browser is already in use.");
        grants.put(grant.token,grant);
        context.startForegroundService(new Intent(context,CollieBrowserService.class)
            .setAction("start").putExtra("grant",grant.token));
    }

    static void stop(BrowserGrant grant) {
        if (grants.remove(grant.token)!=grant) return;
        Context c = grant.owner.host;
        if (service!=null && service.foreground==grant) {
            service.foreground=null;
            if (grants.isEmpty()) service.stopForeground(STOP_FOREGROUND_REMOVE);
            else {
                try { service.promote(grants.values().iterator().next()); }
                catch (RuntimeException unavailable) {
                    // Android may withdraw foreground service eligibility
                    // while the first of several sessions is closing.
                    service.stopForeground(STOP_FOREGROUND_REMOVE);
                    for (BrowserGrant other:snapshot()) other.host.failed(other,"Browser controls closed.");
                }
            }
        }
        c.getSystemService(NotificationManager.class).cancel(id(grant));
        if (grants.isEmpty()) c.stopService(new Intent(c,CollieBrowserService.class));
        else for (BrowserGrant other:snapshot()) refresh(other);
    }

    static boolean view(Intent intent) {
        if (intent==null || !VIEW.equals(intent.getAction())) return false;
        BrowserGrant target=grants.get(intent.getStringExtra("grant"));
        if (target!=null) target.host.showPreview();
        return true;
    }

    static void refresh(BrowserGrant grant) {
        if (grants.get(grant.token)!=grant || !grant.ready) return;
        try { grant.owner.host.getSystemService(NotificationManager.class).notify(id(grant), notification(grant)); }
        catch (RuntimeException unavailable) { grant.host.failed(grant,"Android could not update browser controls."); }
    }

    private static PendingIntent action(BrowserGrant grant,String action) {
        Context c = grant.owner.host;
        int flags = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
        int code = grant.token.hashCode();
        Intent intent = new Intent().setAction(action).putExtra("grant",grant.token)
            .setData(android.net.Uri.parse("collie-browser:session/"+grant.token));
        if (VIEW.equals(action)) {
            intent.setClass(c,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            return PendingIntent.getActivity(c,code,intent,flags);
        }
        return PendingIntent.getService(c,code,intent.setClass(c,CollieBrowserService.class),flags);
    }

    private static Notification notification(BrowserGrant grant) {
        boolean paused = grant.paused;
        String title=paused ? "Collie Browser paused" : "Collie is browsing";
        if (grants.size()>1 || grant.host.slot!=1)
            title="Collie · Browser "+grant.host.slot+(paused ? " paused" : " live");
        PendingIntent open = action(grant,VIEW);
        Notification.Builder builder = new Notification.Builder(grant.owner.host,CHANNEL)
            .setSmallIcon(R.drawable.collie_browser).setOngoing(true).setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE).setCategory(Notification.CATEGORY_SERVICE)
            .setContentTitle(title)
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
        service=this;
        IntentFilter filter = new IntentFilter(Intent.ACTION_SCREEN_OFF);
        if (Build.VERSION.SDK_INT>=33) registerReceiver(screen,filter,Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(screen,filter);
    }

    private void promote(BrowserGrant grant) {
        Notification n=notification(grant);
        if (Build.VERSION.SDK_INT>=34) startForeground(id(grant),n,ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
        else startForeground(id(grant),n);
        foreground=grant;
    }

    @Override public int onStartCommand(Intent intent,int flags,int startId) {
        if (grants.isEmpty()) { stopSelf(startId); return START_NOT_STICKY; }
        BrowserGrant grant=intent==null ? null : grants.get(intent.getStringExtra("grant"));
        if (grant==null) return START_NOT_STICKY;
        String action = intent.getAction();
        if ("start".equals(action)) {
            try {
                if (foreground==null) promote(grant);
                else getSystemService(NotificationManager.class).notify(id(grant),notification(grant));
                for (BrowserGrant other:snapshot()) if (other!=grant) refresh(other);
                grant.host.ready(grant);
            } catch (RuntimeException error) { grant.host.failed(grant,"Android could not start browser controls."); }
        } else if (grant.ready) {
            if ("pause".equals(action)) grant.pause(true);
            if ("resume".equals(action)) grant.pause(false);
            if ("stop".equals(action)) grant.host.stop(grant,false);
        }
        return START_NOT_STICKY;
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public void onDestroy() {
        unregisterReceiver(screen);
        if (service==this) service=null;
        for (BrowserGrant grant:snapshot()) grant.host.failed(grant,"Browser controls closed.");
        stopForeground(STOP_FOREGROUND_REMOVE);
        super.onDestroy();
    }
}
