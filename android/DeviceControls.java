package org.flexscript.collie;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.graphics.Path;
import android.view.Display;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;
import java.util.concurrent.CompletableFuture;

/** Android-only operations for the separately confirmed device session. */
final class DeviceControls {
    private final CollieAccessibilityService service;

    DeviceControls(CollieAccessibilityService service) {this.service=service;}

    private boolean privatePackage(String name) {
        return name.isEmpty() || name.equals(service.getPackageName()) || name.equals("android")
                || name.endsWith(".permissioncontroller") || name.endsWith(".packageinstaller")
                || name.endsWith(".credentialmanager") || name.endsWith(".keychain")
                || name.endsWith(".intentresolver") || name.equals("com.google.android.gms");
    }

    // Permission and installer dialogs must stay on the phone. Restrict
    // System UI to the notification shade and quick settings on an unlocked
    // device. A secure window must also pass the capture check in AppShare.
    boolean accepts(AccessibilityWindowInfo window,AccessibilityNodeInfo root,String name) {
        if (window.getDisplayId()!=Display.DEFAULT_DISPLAY || privatePackage(name)) return false;
        if (name.equals("com.android.systemui")) {
            String title=String.valueOf(window.getTitle());
            if (window.getType()!=AccessibilityWindowInfo.TYPE_SYSTEM) return false;
            if ("NotificationShade".equals(title)||"StatusBar".equals(title)) return true;
            // Android 16 can leave the window title empty. Require a System UI
            // shade container, never accept an unnamed system dialog by default.
            return window.getTitle()==null &&
                    (!root.findAccessibilityNodeInfosByViewId("com.android.systemui:id/notification_panel").isEmpty()
                    || !root.findAccessibilityNodeInfosByViewId("com.android.systemui:id/quick_settings_container").isEmpty());
        }
        return window.getType()==AccessibilityWindowInfo.TYPE_APPLICATION;
    }

    boolean privateControl(AccessibilityNodeInfo node) {
        String id=node.getViewIdResourceName();
        if (id==null) return false;
        return id.endsWith(":id/permission_allow_button") || id.endsWith(":id/permission_message")
                || id.endsWith(":id/biometric_prompt") || id.endsWith(":id/passwordEntry")
                || id.endsWith(":id/pinEntry") || id.endsWith(":id/lockPatternView")
                || id.startsWith("com.android.settings:id/credential_")
                || ("com.android.settings".contentEquals(String.valueOf(node.getPackageName()))
                    && ("android:id/button1".equals(id)||id.endsWith(":id/allow_button")));
    }

    boolean navigate(int key) {
        final int action;
        switch (key) {
            case 1: action=AccessibilityService.GLOBAL_ACTION_HOME;break;
            case 2: action=AccessibilityService.GLOBAL_ACTION_BACK;break;
            case 3: action=AccessibilityService.GLOBAL_ACTION_RECENTS;break;
            case 4: action=AccessibilityService.GLOBAL_ACTION_NOTIFICATIONS;break;
            case 5: action=AccessibilityService.GLOBAL_ACTION_QUICK_SETTINGS;break;
            default: return false;
        }
        return service.performGlobalAction(action);
    }

    // No implicit deep links, extras, shell commands or arbitrary components.
    boolean launch(String requested) {
        if (requested.isEmpty()||requested.length()>128) return false;
        PackageManager pm=service.getPackageManager();
        Intent query=new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
        ComponentName match=null;
        for (ResolveInfo item:pm.queryIntentActivities(query,0)) {
            String name=item.activityInfo.packageName;
            if (!item.activityInfo.exported||privatePackage(name)||name.equals("com.android.systemui")) continue;
            if (!requested.equals(name)&&!requested.equalsIgnoreCase(String.valueOf(item.loadLabel(pm)))) continue;
            ComponentName candidate=new ComponentName(name,item.activityInfo.name);
            if (match!=null&&!match.equals(candidate)) return false;
            match=candidate;
        }
        if (match==null) return false;
        service.startActivity(Intent.makeMainActivity(match).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                | Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED));
        return true;
    }

    boolean gesture(int fromX,int fromY,int toX,int toY,CompletableFuture<Boolean> result) {
        Path path=new Path();
        path.moveTo(fromX,fromY);
        boolean swipe=fromX!=toX || fromY!=toY;
        if (swipe) path.lineTo(toX,toY);
        GestureDescription.Builder builder=new GestureDescription.Builder();
        builder.addStroke(new GestureDescription.StrokeDescription(path,0,swipe?320:60));
        // Android cancels the previous gesture if a new one is dispatched
        // before it finishes. Acknowledge actual completion to the worker.
        return service.dispatchGesture(builder.build(),new AccessibilityService.GestureResultCallback() {
            @Override public void onCompleted(GestureDescription g) {result.complete(true);}
            @Override public void onCancelled(GestureDescription g) {result.complete(false);}
        },null);
    }
}
