package org.flexscript.collie;

import android.accessibilityservice.AccessibilityService;
import android.content.Intent;
import android.view.accessibility.AccessibilityEvent;

/** Android alone binds this service after an explicit user change in Settings. */
public final class CollieAccessibilityService extends AccessibilityService {
    AppShare sharing;
    private void endSharing(){if (sharing!=null) sharing.stop();}
    @Override protected void onServiceConnected(){super.onServiceConnected();HardwareAccessibility.connected(this);}
    @Override public void onAccessibilityEvent(AccessibilityEvent event){HardwareAccessibility.event(this,event);}
    @Override public void onInterrupt(){endSharing();HardwareAccessibility.interrupted(this);}
    @Override public boolean onUnbind(Intent intent){endSharing();HardwareAccessibility.disconnected(this);return super.onUnbind(intent);}
    @Override public void onDestroy(){endSharing();HardwareAccessibility.disconnected(this);super.onDestroy();}
}
