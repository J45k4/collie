package org.flexscript.collie;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.Intent;
import android.os.Bundle;
import android.os.SystemClock;
import android.provider.AlarmClock;
import android.speech.RecognizerIntent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** Separate instrumentation APK. Drive Collie's real voice button and mock
 * only the Android recognizer and Clock. Never put a voice test hook in Collie. */
public final class ClockVoiceTest extends Instrumentation {
    private boolean capture;
    private volatile String speech;
    private volatile Activity activity;
    private final List<Intent> handoffs = Collections.synchronizedList(new ArrayList<>());

    @Override public void onCreate(Bundle args) { super.onCreate(args); capture = args != null && "yes".equals(args.getString("capture")); start(); }

    private final ActivityMonitor monitor = new ActivityMonitor() {
        @Override public ActivityResult onStartActivity(Intent intent) {
            String action = intent.getAction();
            if (RecognizerIntent.ACTION_RECOGNIZE_SPEECH.equals(action)) {
                if (speech == null) return new ActivityResult(Activity.RESULT_CANCELED, null);
                ArrayList<String> results = new ArrayList<>();
                results.add(speech);
                return new ActivityResult(Activity.RESULT_OK,
                    new Intent().putStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS, results));
            }
            if (AlarmClock.ACTION_SET_ALARM.equals(action) || AlarmClock.ACTION_SET_TIMER.equals(action)) {
                handoffs.add(new Intent(intent));
                return new ActivityResult(Activity.RESULT_OK, null);
            }
            return null;
        }
    };

    private static void check(boolean ok, String label) {
        if (!ok) throw new AssertionError(label);
    }

    private View find(View v, String label) {
        if (v.getVisibility() != View.VISIBLE) return null;
        if (label.equals(v.getContentDescription()) ||
            (v instanceof TextView && label.contentEquals(((TextView)v).getText()))) return v;
        if (v instanceof ViewGroup) {
            ViewGroup group = (ViewGroup)v;
            for (int i=0; i<group.getChildCount(); i++) {
                View result = find(group.getChildAt(i), label);
                if (result != null) return result;
            }
        }
        return null;
    }

    private void await(String label, boolean click) {
        long end = SystemClock.uptimeMillis() + 7000;
        boolean[] found = {false};
        while (SystemClock.uptimeMillis() < end) {
            runOnMainSync(() -> {
                if (!activity.hasWindowFocus()) return;
                View view = find(activity.getWindow().getDecorView(), label);
                found[0] = view != null && (!click || (view.isEnabled() && view.performClick()));
            });
            if (found[0]) { waitForIdleSync(); return; }
            SystemClock.sleep(60);
        }
        throw new AssertionError("Missing " + label + ", handoffs " + handoffs.size());
    }

    private void say(String words) { speech = words; await("Voice input", true); }

    private Intent handoff(int count, String action) {
        await("Sent to Clock", false);
        check(handoffs.size() == count, "handoff count");
        Intent intent = handoffs.get(count-1);
        check(action.equals(intent.getAction()), "wrong Clock action");
        check(intent.getBooleanExtra(AlarmClock.EXTRA_SKIP_UI, false), "should skip extra UI");
        return intent;
    }

    private void screenshot(String name) throws Exception {
        if (!capture) return;
        // The activity transition can outlast the first idle event.
        SystemClock.sleep(500);
        waitForIdleSync();
        android.graphics.Bitmap image = getUiAutomation().takeScreenshot();
        try (java.io.FileOutputStream out = activity.openFileOutput(name + ".png", 0)) {
            check(image.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, out), "screenshot");
        } finally { image.recycle(); }
    }

    private void checkPhoneControl() throws Exception {
        // A session without a bound service is sufficient to check ownership.
        // Never enable Android Accessibility or issue device gestures in this test.
        MainActivity host = (MainActivity) activity;
        VmHardware.Context owner = new VmHardware.Context(host, host.getFilesDir());
        check(!HardwareAccessibility.paused(host) && HardwareAccessibility.SESSIONS.isEmpty(),
            "Use an empty emulator with phone control in its default state");
        HardwareAccessibility.Session session = new HardwareAccessibility.Session(
            owner, -1, Collections.emptySet(), 0);
        HardwareAccessibility.registerSession(session);
        try {
            await("Take control", false);
            screenshot("phone-control");
            await("Take control", true);
            await("You have control", false);
            screenshot("phone-manual");
            check(session.closed && HardwareAccessibility.paused(host), "session was not stopped");
            try {
                HardwareAccessibility.registerSession(new HardwareAccessibility.Session(
                    owner, -1, Collections.emptySet(), 0));
                throw new AssertionError("Reopened a session during manual control");
            } catch (VmHardware.Failure error) {
                check("user_control".equals(error.code), "wrong manual control error");
            }
            await("Allow again", true);
            check(!HardwareAccessibility.paused(host) && HardwareAccessibility.SESSIONS.isEmpty(),
                "releasing control should leave old sessions closed");
        } finally {
            session.close();
            HardwareAccessibility.resumeControl(host);
        }
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            addMonitor(monitor);
            String pkg = getTargetContext().getPackageName();
            activity = startActivitySync(new Intent().setClassName(pkg, pkg + ".MainActivity")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
            await("Voice input", false);
            checkPhoneControl();
            say(null);
            check(handoffs.isEmpty(), "cancellation scheduled a clock");
            say("Hey Collie, could you wake me up at seven thirty AM?");
            Intent alarm = handoff(1, AlarmClock.ACTION_SET_ALARM);
            check(alarm.getIntExtra(AlarmClock.EXTRA_HOUR, -1) == 7 &&
                  alarm.getIntExtra(AlarmClock.EXTRA_MINUTES, -1) == 30, "spoken time");
            await("Open Clock", false);
            runOnMainSync(() -> {
                ClockActions actions = ((MainActivity) activity).clockActions;
                Bundle saved = new Bundle();
                actions.save(saved);
                actions.clear();
                actions.restore(saved);
            });
            await("Sent to Clock", false);
            check(handoffs.size() == 1, "restoring the receipt scheduled another alarm");
            // A second voice request should work without first dismissing the receipt.
            say("Can you set a timer for five minutes and ten seconds?");
            check(handoff(2, AlarmClock.ACTION_SET_TIMER).getIntExtra(AlarmClock.EXTRA_LENGTH, 0) == 310,
                "spoken duration");
            await("Dismiss timer card", true);
            say("Wake me at seven");
            await("Edit alarm time", false);
            await("Dismiss alarm card", true);
            say("What alarms are set");
            await("What alarms are set", false);
            check(handoffs.size() == 2, "ambiguous or conversational input was dispatched");
            result.putString("stream", "PASS voice alarm, timer, cancel, ambiguous time, draft and phone control");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable error) {
            result.putString("stream", android.util.Log.getStackTraceString(error));
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
