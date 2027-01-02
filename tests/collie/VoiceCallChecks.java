package org.flexscript.collie;

import android.Manifest;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.speech.RecognitionListener;
import android.speech.SpeechRecognizer;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONObject;
import static org.flexscript.collie.ClockVoiceTest.check;

/** Test APK only. Supply recognition callbacks and model replies offline.
 * The chat engine, views, TTS, audio focus and turn lifetimes are real. */
public final class VoiceCallChecks extends MainActivity {
    private volatile RecognitionListener listener;
    private volatile int starts, releases;
    private volatile boolean requireLogin;
    private final List<String> turns = Collections.synchronizedList(new ArrayList<>());
    private final List<String> answers = Collections.synchronizedList(new ArrayList<>());
    private static final String FIRST = "Start with a blanket, water and a few snacks.";
    private static final String DRAFT = "Help me break down a project into clear next steps.";

    @Override Runnable listenForCall(RecognitionListener mic) {
        check(listener == null, "overlapping microphones");
        listener = mic;
        starts++;
        mic.onReadyForSpeech(new Bundle());
        return () -> {
            check(listener == mic, "unexpected mic release");
            listener = null;
            releases++;
        };
    }

    @Override boolean needsChatLogin() { return requireLogin; }

    @Override void turn(String text, JSONArray unused) throws Exception {
        turns.add(text);
        String reply = turns.size() == 1 ? "Start with a **blanket**, water and a few [snacks](https://example.com/hidden)."
            : turns.size() == 2 ? "Bring a waterproof picnic blanket and choose a spot near a covered shelter."
            : "This reply should stay in chat.";
        JSONObject part = new JSONObject().put("type", "output_text").put("text", reply);
        JSONObject message = new JSONObject().put("type", "message").put("role", "assistant")
            .put("content", new JSONArray().put(part));
        JSONObject response = new JSONObject().put("status", "completed").put("output", new JSONArray().put(message));
        JSONObject event = new JSONObject().put("type", "response.completed").put("response", response)
            .put("_delay_ms", turns.size() >= 3 ? 1500 : 350);
        super.turn(text, new JSONArray().put(event));
    }

    @Override void submitSpoken(String text, Consumer<String> callback) {
        super.submitSpoken(text, reply -> { answers.add(reply); callback.accept(reply); });
    }

    private static Bundle words(String text) {
        Bundle bundle = new Bundle();
        bundle.putStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION,
            new ArrayList<>(Collections.singletonList(text)));
        return bundle;
    }

    private void say(ClockVoiceTest test, String text) {
        test.await("Listening", false);
        test.runOnMainSync(() -> {
            RecognitionListener mic = listener;
            mic.onEndOfSpeech();
            mic.onResults(words(text));
            mic.onResults(words("Duplicate"));
        });
    }

    void exercise(ClockVoiceTest test) throws Exception {
        check(!hasAuthentication(), "requires a signed-out emulator");
        check(checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED,
            "grant RECORD_AUDIO on the disposable emulator first");
        check(CallSpeaker.boundary("A sentence. One more", 0, 15) == 11, "sentence break");
        check(CallSpeaker.boundary("abcdefg🐾xyz", 0, 8) == 7, "split a surrogate pair");
        test.await("Call Collie", false);
        test.screenshot("call-header");
        test.await("Make a plan", true);
        test.await(DRAFT, false);
        test.await("Call Collie", true);
        test.await("Listening", false);
        test.screenshot("call-listening");
        RecognitionListener first = listener;
        test.runOnMainSync(() -> {
            first.onPartialResults(words("Not a final request"));
            first.onError(SpeechRecognizer.ERROR_SPEECH_TIMEOUT);
        });
        test.await("Connecting", false);
        test.await("Listening", false);
        check(starts == 2 && releases == 1 && turns.isEmpty(),
            "expected one retry after silence, got " + starts + " starts, " + releases + " releases, turns " + turns);
        test.runOnMainSync(() -> listener.onError(SpeechRecognizer.ERROR_RECOGNIZER_BUSY));
        test.await("Reconnecting", false);
        test.await("Listening", false);
        check(starts == 3 && releases == 2 && turns.isEmpty(), "busy recognizer replayed a turn");
        RecognitionListener stale = listener;
        test.await("Mute microphone", true);
        test.await("Mic muted", false);
        test.runOnMainSync(() -> stale.onResults(words("Muted request")));
        check(listener == null && turns.isEmpty(), "late muted recognition");
        test.await("Unmute microphone", true);
        say(test, "What should I pack for a picnic?");
        test.await("Speaking", false);
        check(listener == null && FIRST.equals(answers.get(0)), "mic or spoken markup during playback " + answers);
        test.screenshot("call-speaking");
        test.await("Listening", false);
        check(starts == 5 && turns.size() == 1, "TTS completion failed to reopen one mic");
        say(test, "And if it rains?");
        test.await("Speaking", false);
        test.await("Mute microphone", true);
        test.await("Skip spoken reply", true);
        test.await("Mic muted", false);
        check(listener == null && turns.size() == 2, "skip overrode mute");
        test.await("Unmute microphone", true);
        say(test, "Cancel this answer");
        test.await("Stop response", true);
        test.await("Listening", false);
        check(turns.size() == 3 && "".equals(answers.get(2)), "stopping a reply ended the call or spoke a cancellation");
        say(test, "Set a timer for two minutes");
        test.await("Sent to Clock", false);
        test.await("Listening", false);
        check(turns.size() == 3 && "Timer sent to Clock.".equals(answers.get(3)), "missed spoken Clock shortcut");
        say(test, "Hang up!");
        test.await("Call Collie", false);
        test.await(DRAFT, false);
        check(turns.size() == 3 && starts == releases, "hang-up sent to the model or mic leaked");

        test.await("Call Collie", true);
        say(test, "Please wait a moment");
        test.await("Stop response", false);
        test.await("End call", true);
        test.await("This reply should stay in chat.", false);
        test.await(DRAFT, false);
        check(listener == null && starts == releases && turns.size() == 4, "hang-up restarted microphone");
        test.await("Call Collie", true);
        test.await("Listening", false);
        RecognitionListener last = listener;
        test.runOnMainSync(() -> { onWindowFocusChanged(false); onWindowFocusChanged(true); });
        test.await("Call Collie", false);
        test.runOnMainSync(() -> last.onResults(words("Late request")));
        check(listener == null && starts == releases && turns.size() == 4, "focus loss resumed the call");
        check(turns.get(0).equals("What should I pack for a picnic?") && turns.get(1).equals("And if it rains?"),
            "wrong chat turns " + turns);
        test.await("Call Collie", true);
        test.await("Listening", false);
        test.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK);
        test.await("Call Collie", false);
        check(listener == null && starts == releases, "Back left the mic open");
        test.await("Call Collie", true);
        say(test, "Read this aloud");
        test.await("Speaking", false);
        test.await("End call", true);
        test.await("Call Collie", false);
        check(listener == null && starts == releases && turns.size() == 5, "hang-up during speech failed");
        test.await("Call Collie", true);
        test.await("Listening", false);
        test.await("Mute microphone", true);
        test.await("Mic muted", false);
        test.typeCall("I can only type for now.", true, "call-typing-muted");
        test.await("Speaking", false);
        test.await("Skip spoken reply", true);
        test.await("Mic muted", false);
        check(listener==null && turns.size()==6 && turns.get(5).equals("I can only type for now."), "typed fallback changed the mic or message");
        test.await("Unmute microphone", true);
        test.await("Listening", false);
        RecognitionListener beforeTyping = listener;
        check(beforeTyping != null, "Android speech was not listening");
        test.typeCall("Which gate should I go to?", false, "call-typing-listening");
        test.runOnMainSync(() -> beforeTyping.onResults(words("Late speech after typing")));
        test.await("Speaking", false);
        check(listener == null && releases == starts, "Android speech captured playback");
        test.await("Listening", false);
        test.awaitVisible("Mute microphone");
        check(listener != null && listener != beforeTyping && starts == releases + 1 &&
            turns.size() == 7 && turns.get(6).equals("Which gate should I go to?"),
            "typing while listening lost or duplicated the turn or stopped recognition");
        test.await("End call", true);
        test.await(DRAFT, false);
        requireLogin = true;
        test.await("Call Collie", true);
        say(test, "A message that needs sign-in");
        test.await("Sign-in required", false);
        test.await("Not now", true);
        test.await("Call Collie", false);
        test.await(DRAFT, false);
        check(listener == null && starts == releases && turns.size() == 7, "sign-in lost the existing draft or sent a turn");
    }
}
