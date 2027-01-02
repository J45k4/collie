package org.flexscript.collie;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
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

/** Separate instrumentation APK. Drive the real launch paths with simulated
 * callers, speech and Clock. Never put a voice test hook in Collie. */
public final class ClockVoiceTest extends Instrumentation {
    private boolean capture, calls, webrtc;
    private volatile String speech;
    private volatile Activity activity;
    private final List<Intent> prompts = Collections.synchronizedList(new ArrayList<>());
    private final List<Intent> handoffs = Collections.synchronizedList(new ArrayList<>());
    private volatile boolean simulateGoogle;
    private static final String GOOGLE = "com.google.android.googlequicksearchbox";

    // The test application supplies Android's caller information. Nothing in
    // the installed app accepts an arbitrary package as a launch parameter.
    public static final class GoogleLaunchActivity extends MainActivity {
        Uri origin = android.os.Build.VERSION.SDK_INT >= 34 ? null : Uri.parse("android-app://" + GOOGLE);
        @Override public String getLaunchedFromPackage() { return GOOGLE; }
        @Override public android.app.ComponentCaller getCurrentCaller() { return null; }
        @Override public Uri getReferrer() { return origin; }
    }

    @Override public Activity newActivity(ClassLoader loader, String name, Intent intent)
            throws ClassNotFoundException, IllegalAccessException, InstantiationException {
        if (webrtc && name.equals(MainActivity.class.getName())) return new LiveVoiceChecks();
        if (calls && name.equals(MainActivity.class.getName())) return new VoiceCallChecks();
        if (simulateGoogle && name.equals(MainActivity.class.getName())) return new GoogleLaunchActivity();
        return super.newActivity(loader, name, intent);
    }

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        capture = args != null && "yes".equals(args.getString("capture"));
        calls = args != null && "yes".equals(args.getString("calls"));
        webrtc = args != null && "yes".equals(args.getString("webrtc"));
        start();
    }

    @Override public void callActivityOnResume(Activity next) {
        super.callActivityOnResume(next);
        if (next instanceof MainActivity) activity = next;
    }

    private final ActivityMonitor monitor = new ActivityMonitor() {
        @Override public ActivityResult onStartActivity(Intent intent) {
            String action = intent.getAction();
            if (RecognizerIntent.ACTION_RECOGNIZE_SPEECH.equals(action)) {
                prompts.add(new Intent(intent));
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

    static void check(boolean ok, String label) {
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

    void await(String label, boolean click) {
        long end = SystemClock.uptimeMillis() + (calls || webrtc ? 18000 : 7000);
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

    private void tapCallControl(String label) {
        awaitVisible(label);
        int[] point=new int[2];
        runOnMainSync(() -> {
            View control=find(activity.getWindow().getDecorView(),label);
            check(control!=null && control.isEnabled(),"disabled call control "+label);
            control.getLocationOnScreen(point);
            point[0]+=control.getWidth()/2;
            point[1]+=control.getHeight()/2;
        });
        long down=SystemClock.uptimeMillis();
        for (int action:new int[]{android.view.MotionEvent.ACTION_DOWN,android.view.MotionEvent.ACTION_UP}) {
            android.view.MotionEvent touch=android.view.MotionEvent.obtain(down,SystemClock.uptimeMillis(),action,point[0],point[1],0);
            touch.setSource(android.view.InputDevice.SOURCE_TOUCHSCREEN);
            try { sendPointerSync(touch); } finally { touch.recycle(); }
        }
        waitForIdleSync();
    }

    void typeCall(String text, boolean keyboard, String captureName) throws Exception {
        tapCallControl("Message during call");
        if (android.os.Build.VERSION.SDK_INT>=30 && capture) {
            long end=SystemClock.uptimeMillis()+5000;
            boolean[] shown={false};
            while (SystemClock.uptimeMillis()<end && !shown[0]) {
                runOnMainSync(() -> {
                    View root=activity.getWindow().getDecorView();
                    shown[0]=root.getRootWindowInsets().isVisible(android.view.WindowInsets.Type.ime());
                });
                SystemClock.sleep(90);
            }
            check(shown[0],"software keyboard did not open during the call");
        }
        runOnMainSync(() -> {
            android.widget.EditText edit=(android.widget.EditText)find(activity.getWindow().getDecorView(),"Message during call");
            check(edit!=null && edit.hasFocus(),"call editor cannot receive keyboard focus");
            android.view.inputmethod.InputConnection input=edit.onCreateInputConnection(new android.view.inputmethod.EditorInfo());
            check(input!=null && input.commitText(text,1),"IME could not type in the call editor");
        });
        waitForIdleSync();
        SystemClock.sleep(450);
        awaitVisible("End call");
        awaitVisible("Send during call");
        screenshot(captureName);
        if (keyboard) {
            runOnMainSync(() -> {
                android.widget.EditText edit=(android.widget.EditText)find(activity.getWindow().getDecorView(),"Message during call");
                check(edit!=null && edit.hasFocus() && text.equals(edit.getText().toString()),"call editor lost draft or focus");
                android.view.inputmethod.EditorInfo info=new android.view.inputmethod.EditorInfo();
                android.view.inputmethod.InputConnection input=edit.onCreateInputConnection(info);
                int action=info.imeOptions & android.view.inputmethod.EditorInfo.IME_MASK_ACTION;
                check(input!=null && (info.imeOptions & android.view.inputmethod.EditorInfo.IME_FLAG_NO_ENTER_ACTION)==0
                    && action==android.view.inputmethod.EditorInfo.IME_ACTION_SEND && input.performEditorAction(action),
                    "the keyboard does not offer Send");
            });
        } else tapCallControl("Send during call");
        waitForIdleSync();
        runOnMainSync(() -> {
            View view = find(activity.getWindow().getDecorView(), "Message during call");
            check(view instanceof TextView && ((TextView)view).length()==0, "accepted draft was not cleared");
        });
    }

    void awaitVisible(String label) {
        long end = SystemClock.uptimeMillis() + 4000;
        boolean[] visible = {false};
        while (SystemClock.uptimeMillis() < end) {
            runOnMainSync(() -> {
                View view = find(activity.getWindow().getDecorView(), label);
                android.graphics.Rect bounds = new android.graphics.Rect();
                visible[0] = view != null && view.getGlobalVisibleRect(bounds) && bounds.height() == view.getHeight();
            });
            if (visible[0]) return;
            SystemClock.sleep(60);
        }
        throw new AssertionError("Offscreen during call: " + label);
    }

    private void say(String words) { speech = words; await("Voice input", true); }

    private Intent launcher(String name) {
        String pkg = getTargetContext().getPackageName();
        return Intent.makeMainActivity(new ComponentName(pkg, pkg + name))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED);
    }

    private void launchVoice(String words) {
        int before = prompts.size();
        speech = words;
        // Even a launcher providing its own recognition "result" cannot dictate.
        Intent launch = launcher(".CollieVoice").putStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS,
            new ArrayList<>(Collections.singletonList("Set a timer for eight hours")));
        getTargetContext().startActivity(launch);
        awaitPrompt(before);
    }

    private void awaitPrompt(int before) {
        long end = SystemClock.uptimeMillis() + 7000;
        while (prompts.size() == before && SystemClock.uptimeMillis() < end) SystemClock.sleep(40);
        waitForIdleSync();
        check(prompts.size() == before + 1, "expected one speech prompt per voice launch");
        Intent prompt = prompts.get(before);
        check(prompt.getComponent() != null && prompt.getIntExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 0) == 1,
            "expected one result from an explicit system recognizer");
    }

    private void checkGoogleLaunch() {
        int before = prompts.size();
        int clocks = handoffs.size();
        speech = null;
        simulateGoogle = true;
        GoogleLaunchActivity host = (GoogleLaunchActivity) startActivitySync(
            launcher(".MainActivity").setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK)
                .setPackage(getTargetContext().getPackageName()));
        awaitPrompt(before);
        await("Voice input", false);
        runOnMainSync(() -> {
            host.origin = Uri.parse("android-app://com.sec.android.app.launcher");
            host.onNewIntent(launcher(".MainActivity"));
            host.origin = null;
            host.onNewIntent(launcher(".MainActivity"));
            host.origin = Uri.parse("android-app://" + GOOGLE + ".other");
            host.onNewIntent(launcher(".MainActivity"));
            host.origin = Uri.parse("android-app://" + GOOGLE);
            host.onNewIntent(launcher(".MainActivity").putExtra(Intent.EXTRA_REFERRER, host.origin));
            host.onNewIntent(launcher(".MainActivity").putExtra(Intent.EXTRA_REFERRER_NAME, host.origin.toString()));
            host.onNewIntent(launcher(".MainActivity").addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY));
            host.onNewIntent(launcher(".MainActivity").putExtra("safe_mode", false));
            host.onNewIntent(launcher(".MainActivity").setAction(Intent.ACTION_VIEW));
        });
        waitForIdleSync();
        check(prompts.size() == before + 1, "an ambiguous or stale launch reopened the microphone");
        runOnMainSync(() -> host.onNewIntent(launcher(".MainActivity")));
        awaitPrompt(before + 1);
        await("Voice input", false);
        speech = "Set a timer for four minutes";
        runOnMainSync(() -> {
            host.origin = Uri.parse("android-app://com.google.android.apps.bard");
            host.onNewIntent(launcher(".MainActivity"));
        });
        awaitPrompt(before + 2);
        check(handoff(clocks + 1, AlarmClock.ACTION_SET_TIMER).getIntExtra(AlarmClock.EXTRA_LENGTH, 0) == 240,
            "Gemini launch did not use spoken input");
        await("Dismiss timer card", true);
        speech = null;
        runOnMainSync(() -> {
            host.origin = Uri.parse("android-app://com.google.android.apps.googleassistant");
            Intent open = launcher(".MainActivity");
            open.removeCategory(Intent.CATEGORY_LAUNCHER);
            host.onNewIntent(open);
        });
        awaitPrompt(before + 3);
        await("Voice input", false);
        check(handoffs.size() == clocks + 1, "cancel after Google Assistant launch scheduled a timer");
    }

    private void checkLauncher() throws Exception {
        MainActivity host = (MainActivity) activity;
        PackageManager pm = host.getPackageManager();
        Intent normal = pm.getLaunchIntentForPackage(host.getPackageName());
        check(normal != null && normal.getComponent().equals(launcher(".MainActivity").getComponent()),
            "package-only launch must open normal Collie");
        int before = prompts.size();
        int clocks = handoffs.size();
        speech = "Set a timer for eight hours";
        runOnMainSync(() -> {
            host.onNewIntent(launcher(".CollieVoice").addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY));
            host.onNewIntent(launcher(".CollieVoice").putExtra("safe_mode", false));
            host.onNewIntent(launcher(".CollieVoice").setAction(Intent.ACTION_VIEW));
        });
        await("What alarms are set", false);
        check(prompts.size() == before, "history or non-launcher intent opened voice");
        String saved = host.getPreferences(0).getString("session", "");
        if (pm.queryIntentActivities(new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH),
                PackageManager.MATCH_SYSTEM_ONLY | PackageManager.MATCH_DEFAULT_ONLY).isEmpty()) {
            getTargetContext().startActivity(launcher(".CollieVoice"));
            await("Collie Voice needs a system speech recognizer. Use the chat mic or type instead.", false);
            check(prompts.size() == before && handoffs.size() == clocks, "untrusted recognizer fallback");
            return;
        }
        launchVoice(null);
        await("Voice input", false);
        check(!saved.equals(host.getPreferences(0).getString("session", "")), "voice replaced an existing draft");
        java.io.File file = new java.io.File(host.getFilesDir(), "workspaces/" + saved + "/drafts.json");
        check(new org.json.JSONObject(new String(java.nio.file.Files.readAllBytes(file.toPath()),
            java.nio.charset.StandardCharsets.UTF_8)).getString("draft").equals("What alarms are set"),
            "draft did not survive voice launch");
        runOnMainSync(() -> {
            host.clockActions.resumeVoice();
            host.clockActions.resumeVoice();
        });
        check(prompts.size() == before + 1 && handoffs.size() == clocks, "cancel or focus change replayed speech");
        launchVoice("Set a timer for three minutes");
        check(handoff(clocks + 1, AlarmClock.ACTION_SET_TIMER).getIntExtra(AlarmClock.EXTRA_LENGTH, 0) == 180,
            "voice launcher ignored spoken time");
        await("Dismiss timer card", true);
        check(!host.hasAuthentication(), "voice test requires a signed-out emulator");
        launchVoice("Explain why the sky is blue");
        await("Sign-in required", false);
        await("Not now", true);
        await("Explain why the sky is blue", false);
        // Android can recreate the activity with the previous launcher intent.
        // The outstanding speech request is deliberately absent from saved state.
        check(launcher(".CollieVoice").getComponent().equals(host.getIntent().getComponent()), "alias not delivered");
        runOnMainSync(host::recreate);
        long end = SystemClock.uptimeMillis() + 7000;
        while (activity == host && SystemClock.uptimeMillis() < end) SystemClock.sleep(40);
        check(activity != host, "did not recreate voice activity");
        await("Explain why the sky is blue", false);
        check(prompts.size() == before + 3 && handoffs.size() == clocks + 1, "voice replay or injected handoff");
        checkGoogleLaunch();
    }

    private Intent handoff(int count, String action) {
        await("Sent to Clock", false);
        check(handoffs.size() == count, "handoff count");
        Intent intent = handoffs.get(count-1);
        check(action.equals(intent.getAction()), "wrong Clock action");
        check(intent.getBooleanExtra(AlarmClock.EXTRA_SKIP_UI, false), "should skip extra UI");
        return intent;
    }

    void screenshot(String name) throws Exception {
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
            activity = startActivitySync(launcher(".MainActivity").addFlags(Intent.FLAG_ACTIVITY_CLEAR_TASK));
            if (webrtc) {
                ((LiveVoiceChecks)activity).exercise(this);
                result.putString("stream", "PASS live WebRTC, typing while listening, muted and busy, parallel browsers, concurrent tools, out-of-order results, approval, cancellation, call isolation and fallback");
                finish(Activity.RESULT_OK, result);
                return;
            }
            if (calls) {
                ((VoiceCallChecks)activity).exercise(this);
                result.putString("stream", "PASS hands-free calls, typing while listening and muted, spoken replies, resumed listening, silence, skip, hang-up, focus loss and stale callbacks");
                finish(Activity.RESULT_OK, result);
                return;
            }
            await("Voice input", false);
            check(prompts.isEmpty(), "regular launcher opened speech");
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
            checkLauncher();
            result.putString("stream", "PASS voice alarm, timer, cancel, ambiguous time, draft, launcher and phone control"
                + (simulateGoogle ? " with simulated Google launches" : " with no system recognizer"));
            finish(Activity.RESULT_OK, result);
        } catch (Throwable error) {
            result.putString("stream", android.util.Log.getStackTraceString(error));
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
