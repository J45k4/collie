package org.flexscript.collie;

import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Host-owned so a mini-app or customized chat cannot hide or invoke the
 * control switch. Reviewing a request never starts a phone session. */
final class PhoneControlBar extends LinearLayout {
    private final MainActivity host;
    private final TextView label;
    private final Button action,cancel;
    private final Runnable refresh = this::render;
    private boolean showingPause;
    private HardwareConsent.PhoneReview review;

    PhoneControlBar(MainActivity host) {
        super(host);
        this.host = host;
        setGravity(Gravity.CENTER_VERTICAL);
        setPadding(dp(16), dp(8), dp(12), dp(8));
        setBackgroundColor(0xff1a2924);
        setVisibility(View.GONE);
        label = new TextView(host);
        label.setTextColor(0xffe6f0e2);
        label.setTextSize(15);
        label.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        addView(label, new LayoutParams(0, -2, 1));
        cancel = new Button(host);
        cancel.setText("Cancel");
        cancel.setAllCaps(false);
        cancel.setTextColor(0xffe6f0e2);
        cancel.setBackgroundColor(0);
        cancel.setFilterTouchesWhenObscured(true);
        cancel.setOnClickListener(v -> {
            if (host.hardwareResumed && host.hasWindowFocus() && review != null) review.cancel();
        });
        addView(cancel, new LayoutParams(-2, dp(48)));
        action = new Button(host);
        action.setFilterTouchesWhenObscured(true);
        action.setAllCaps(false);
        action.setTextSize(14);
        action.setPadding(dp(14), 0, dp(14), 0);
        action.setTextColor(0xff10151a);
        GradientDrawable pill = new GradientDrawable();
        pill.setColor(0xffc5e3ae);
        pill.setCornerRadius(dp(18));
        action.setBackground(pill);
        addView(action, new LayoutParams(-2, dp(48)));
        action.setOnClickListener(v -> {
            if (!host.hardwareResumed || !host.hasWindowFocus()) return;
            if (review != null) { review.open(); return; }
            // Bind to the visible action. A stale Take control click must
            // never turn access back on if another window paused it first.
            if (showingPause) HardwareAccessibility.resumeControl(host);
            else HardwareAccessibility.pauseControl(host);
            render();
        });
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }

    void watch() { HardwareAccessibility.watchControls(refresh); render(); }
    void stopWatching() { HardwareAccessibility.unwatchControls(refresh); review = null; }

    private void render() {
        boolean paused = HardwareAccessibility.paused(host);
        boolean active = !HardwareAccessibility.SESSIONS.isEmpty();
        review = paused || active ? null : host.hardwareConsent.phoneReview();
        setVisibility(paused || active || review != null ? View.VISIBLE : View.GONE);
        cancel.setVisibility(review != null ? View.VISIBLE : View.GONE);
        if (review != null) {
            label.setText("Phone control needs approval");
            action.setVisibility(View.VISIBLE);
            action.setText("Review");
            return;
        }
        if (!paused && !active) return;
        showingPause = paused;
        label.setText(!paused ? "Phone control active" :
            active ? "Finishing the current action…" : "You have control");
        action.setVisibility(paused && active ? View.GONE : View.VISIBLE);
        action.setText(paused ? "Allow again" : "Take control");
    }
}
