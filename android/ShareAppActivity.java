package org.flexscript.collie;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.ResolveInfo;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;

/** A private Android screen. Neither the VM nor an intent can pick or approve an app. */
public final class ShareAppActivity extends Activity {
    static final int REVIEW_IN_CHAT=RESULT_FIRST_USER;
    private static final int INK=0xff10171b, TEXT=0xffedf2ed, LIGHT=0xffbdea9f;
    private ScrollView scroll;
    private LinearLayout body;
    private boolean reserved,device,local;
    private CollieAccessibilityService shownService;
    private final Runnable connectionChanged=()->{
        if (reserved && !isFinishing() && shownService!=HardwareAccessibility.service) showPage();
    };
    private ComponentName choice;
    private String label;

    @Override public void onCreate(Bundle ignored) {
        super.onCreate(ignored);
        device=getIntent().getBooleanExtra("device",false);
        local=getIntent().getBooleanExtra("local",false);
        if (local && Build.VERSION.SDK_INT>=34) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,()->{
                    if (reserved && !isFinishing() && !HardwareAccessibility.paused(this))
                        setResult(REVIEW_IN_CHAT);
                    finish();
                });
        }
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        scroll=new ScrollView(this);
        scroll.setBackgroundColor(INK);
        scroll.setFillViewport(true);
        if (Build.VERSION.SDK_INT>=30) {
            scroll.setOnApplyWindowInsetsListener((v,insets)->{
                android.graphics.Insets edges=insets.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.displayCutout());
                v.setPadding(edges.left,edges.top,edges.right,edges.bottom);
                return WindowInsets.CONSUMED;
            });
        }
        body=new LinearLayout(this);
        body.setPadding(dp(20),dp(14),dp(20),dp(24));
        body.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(body);
        setContentView(scroll);
    }
    @Override public void onResume() {
        super.onResume();
        if (!reserved) reserved=HardwareAccessibility.enterExclusive();
        if (!reserved) {
            Toast.makeText(this, "Close phone control, app sharing or desktop approvals first.", Toast.LENGTH_LONG).show();
            finish();
            return;
        }
        if (local) HardwareAccessibility.watchControls(connectionChanged);
        showPage();
    }
    @Override public void onPause() {
        if (local) HardwareAccessibility.unwatchControls(connectionChanged);
        super.onPause();
    }
    @Override public void onStop() {
        // A picker left in the background must not block other phone controls
        // or keep a previous confirmation armed when the user returns.
        if (reserved) {
            reserved=false;
            choice=null;
            HardwareAccessibility.leaveExclusive();
        }
        super.onStop();
    }
    @Override public boolean dispatchTouchEvent(MotionEvent event) {
        int mask=MotionEvent.FLAG_WINDOW_IS_OBSCURED;
        if (Build.VERSION.SDK_INT>=29) mask|=MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED;
        return (event.getFlags()&mask)!=0 || super.dispatchTouchEvent(event);
    }
    private int dp(int value) {return Math.round(value*getResources().getDisplayMetrics().density);}
    private void label(String text,int size) {
        TextView v=new TextView(this);
        v.setText(text);v.setTextSize(size);v.setTextColor(size>20?TEXT:0xffbfd0cf);
        if (size>20) v.setTypeface(Typeface.DEFAULT_BOLD);
        v.setLineSpacing(dp(2),1);
        v.setPadding(0,dp(9),0,dp(8));body.addView(v);
    }
    private void button(String text,boolean primary,Runnable action) {
        Button b=new Button(this);
        b.setAllCaps(false);b.setText(text);b.setTextSize(16);b.setTextColor(primary?INK:TEXT);
        b.setGravity(Gravity.CENTER_VERTICAL|(primary?Gravity.CENTER_HORIZONTAL:Gravity.START));
        b.setPadding(dp(16),dp(11),dp(16),dp(11));b.setMinHeight(dp(52));b.setFilterTouchesWhenObscured(true);
        GradientDrawable bg=new GradientDrawable();bg.setColor(primary?LIGHT:0xff202d34);bg.setCornerRadius(dp(15));
        b.setBackground(bg);
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.topMargin=dp(8);body.addView(b,lp);
        b.setOnClickListener(v->{if (reserved&&hasWindowFocus()&&!isFinishing()) action.run();});
    }
    private void showPage() {
        body.removeAllViews();
        scroll.scrollTo(0,0);
        if (!local || Build.VERSION.SDK_INT<34 || HardwareAccessibility.paused(this)) {
            button(choice==null?"‹  Back to Collie":"‹  Choose another app",false,()->{
                if (choice==null) finish();else {choice=null;showPage();}
            });
        }
        if (Build.VERSION.SDK_INT<34) {
            label("Android 14 or newer required",23);
            label("Collie needs Android’s window capture to check protected screens.",16);return;
        }
        if (HardwareAccessibility.paused(this)) {
            label("You have control",24);
            label("Choose Allow again in Collie before starting a new session.",16);return;
        }
        shownService=HardwareAccessibility.service;
        if (shownService==null) {
            boolean enabled=HardwareAccessibility.enabled(this);
            String name=getString(R.string.accessibility_label);
            if (local) label("Step 1 of 2 · Android permission",15);
            label(enabled?"Connecting to Accessibility…":local?"Enable phone control":device?"Share device":"Share an app",26);
            if (!enabled && HardwareAccessibility.previewEnabled(this))
                label("Collie Preview is enabled. Its “Collie device control” switch only works in Preview.",16);
            label(enabled?"Collie is waiting for Android to connect. If this takes a while, check that “"+name+"” is on.":
                    "In Android Accessibility, turn on “"+name+"”. You may find it under Installed apps.",16);
            label(local?"Return to Collie and tap Start on Home to approve this task.":
                    "Return to Collie to confirm sharing.",16);
            button("Open Accessibility",true,()->startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)));
            if (local) button("Cancel",false,this::finish);
            else if (enabled) button("Check again",false,this::showPage);
            return;
        }
        if (local) {
            label("Step 2 of 2 · Accessibility is on",15);
            label("Let Collie use this phone?",26);
            label("Collie will start on your Home screen. Astra and Terra can tap, swipe and see everything on screen, including notifications. The final screenshot stays in chat.",16);
            label("Keep private details off screen. Tap Stop or lock your phone to stop. Control ends with this task or after 15 minutes.",16);
            button("Start on Home",true,()->{
                if (shownService!=HardwareAccessibility.service) {showPage();return;}
                // Return only an explicit user decision. The owner rechecks
                // its turn and obtains its own exclusive reservation.
                reserved=false;
                HardwareAccessibility.leaveExclusive();
                setResult(RESULT_OK);
                finish();
            });
            button("Cancel",false,this::finish);
            return;
        }
        if (device) {
            label("Share this device?",26);
            label("For up to 15 minutes, a computer authorized for Android debugging can see your entire screen, including notifications, switch apps, type and use system controls.",16);
            label("Only share with a trusted computer. Screen views requested by Collie go to the model and stay in chat. Keep private information off screen.",16);
            label("Sharing starts on Home. Tap Stop or lock the phone to disconnect. Switching apps keeps sharing active.",16);
            label("In Collie Desktop, choose Apps → Android → Connect device within two minutes.",16);
            button("Share device",true,this::startSharing);
            return;
        }
        if (choice!=null) {
            label("Share "+label+"?",26);
            label(choice.getPackageName(),14);
            label("A computer authorized for Android debugging can see this app, tap its controls, scroll and type for up to 15 minutes. A Collie chat can send screenshots to the model and save them in its history.",16);
            label("Use only a trusted computer. Keep private information out of this app. Switch apps or tap Stop on this phone to end the session.",16);
            label("Next, choose Apps → Android → Connect app in Collie Desktop within two minutes.",16);
            button("Share "+label,true,this::startSharing);
            return;
        }
        label("Share an app",27);
        label("Choose one app to use from Collie Desktop on a connected computer.",16);
        Intent launcher=new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
        List<ResolveInfo> apps=new ArrayList<>(getPackageManager().queryIntentActivities(launcher,0));
        apps.sort(new ResolveInfo.DisplayNameComparator(getPackageManager()));
        HashSet<String> seen=new HashSet<>();
        for (ResolveInfo item:apps) {
            String name=item.activityInfo.packageName;
            if (!item.activityInfo.exported||!seen.add(name)||name.equals(getPackageName())
                    ||name.equals("com.android.settings")||name.equals("com.android.systemui")
                    ||name.endsWith(".permissioncontroller")||name.endsWith(".packageinstaller")) continue;
            String title=HardwareAccessibility.text(item.loadLabel(getPackageManager()),48).replace('\n',' ');
            button(title,false,()->{
                choice=new ComponentName(name,item.activityInfo.name);
                label=title;showPage();
            });
        }
    }
    private void startSharing() {
        if (Build.VERSION.SDK_INT<34 || (!device&&choice==null)) return;
        CollieAccessibilityService service=HardwareAccessibility.service;
        if (service==null||HardwareAccessibility.paused(this)) {showPage();return;}
        AppShare session=new AppShare(service,device,device?null:choice.getPackageName(),device?"device":label);
        try {
            session.start();
            reserved=false; // AppShare now owns the exclusive reservation.
            Intent target=device?new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME):Intent.makeMainActivity(choice);
            startActivity(target.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            finish();
        } catch (Exception error) {
            if (!reserved) {session.stop();finish();}
            Toast.makeText(this,"Couldn’t start sharing. Check device control and try again.",Toast.LENGTH_LONG).show();
        }
    }
}
