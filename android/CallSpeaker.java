package org.flexscript.collie;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.os.Handler;
import android.os.Looper;
import android.speech.tts.TextToSpeech;
import android.speech.tts.UtteranceProgressListener;
import java.util.function.Consumer;

/** One Android speech engine per call. Only the current utterance can reopen the mic. */
final class CallSpeaker {
    private final Handler main = new Handler(Looper.getMainLooper());
    private final AudioManager audio;
    private final AudioAttributes attributes = new AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ASSISTANT).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build();
    private final Consumer<String> failure;
    private final Runnable finished;
    private TextToSpeech engine;
    private AudioFocusRequest focus;
    private String text, utterance;
    private int offset, sequence, focusSerial;
    private final Runnable timeout = () -> fail("Speech playback timed out. Check your phone’s text-to-speech settings.");

    CallSpeaker(Context context, Runnable ready, Runnable finished, Consumer<String> failure) {
        this.finished = finished;
        this.failure = failure;
        audio = context.getSystemService(AudioManager.class);
        engine = new TextToSpeech(context.getApplicationContext(), status -> main.post(() -> {
            if (engine == null) return;
            main.removeCallbacks(timeout);
            try {
                if (status == TextToSpeech.SUCCESS && engine.getVoice() != null &&
                        engine.setAudioAttributes(attributes) == TextToSpeech.SUCCESS &&
                        engine.setOnUtteranceProgressListener(progress) == TextToSpeech.SUCCESS) {
                    ready.run();
                    return;
                }
            } catch (RuntimeException unavailable) { /* Service disconnected. */ }
            fail("Choose a working voice in Android’s text-to-speech settings, then call again.");
        }));
        main.postDelayed(timeout, 15000);
    }

    private final UtteranceProgressListener progress = new UtteranceProgressListener() {
        @Override public void onStart(String id) {}
        @Override public void onDone(String id) {
            main.post(() -> {
                if (utterance == null || !utterance.equals(id)) return;
                if (offset < text.length()) next();
                else { stop(); finished.run(); }
            });
        }
        @Override public void onError(String id) {
            main.post(() -> {
                if (utterance != null && utterance.equals(id)) fail("Couldn’t read this reply aloud. The text is in chat.");
            });
        }
        @Override public void onStop(String id, boolean interrupted) { onError(id); }
    };

    private void fail(String reason) {
        if (engine != null) failure.accept(reason);
    }

    void speak(String answer) {
        if (engine == null) return;
        try {
            int serial = ++focusSerial;
            AudioFocusRequest request = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes).setWillPauseWhenDucked(true)
                .setOnAudioFocusChangeListener(change -> {
                    if (change < 0 && focus != null && serial == focusSerial)
                        fail("Another app took over audio. Call ended.");
                }, main).build();
            if (audio.requestAudioFocus(request) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
                fail("Audio is in use. Try calling again when it’s available.");
                return;
            }
            focus = request;
            text = answer;
            offset = 0;
            next();
        } catch (RuntimeException unavailable) { fail("Couldn’t start speech playback."); }
    }

    // Keep requests below Android's length limit. Prefer a sentence boundary,
    // then a word boundary, and never break a UTF-16 surrogate pair.
    static int boundary(String value, int start, int limit) {
        int end = Math.min(value.length(), start + limit);
        if (end == value.length()) return end;
        int space = -1;
        for (int i = end; i > start + limit / 2; --i) {
            if (!Character.isWhitespace(value.charAt(i))) continue;
            if (space < 0) space = i;
            if (".!?\n。！？".indexOf(value.charAt(i - 1)) >= 0) return i;
        }
        if (space > start) return space;
        return Character.isHighSurrogate(value.charAt(end - 1)) ? end - 1 : end;
    }

    private void next() {
        int end = boundary(text, offset, Math.min(1200, TextToSpeech.getMaxSpeechInputLength() - 1));
        String part = text.substring(offset, end);
        offset = end;
        while (offset < text.length() && Character.isWhitespace(text.charAt(offset))) offset++;
        utterance = "collie-" + (++sequence);
        main.removeCallbacks(timeout);
        main.postDelayed(timeout, 30000L + part.length() * 250L);
        try {
            if (engine.speak(part, TextToSpeech.QUEUE_FLUSH, null, utterance) == TextToSpeech.SUCCESS) return;
        } catch (RuntimeException unavailable) { /* Service disconnected. */ }
        fail("Couldn’t read this reply aloud. The text is in chat.");
    }

    void stop() {
        main.removeCallbacks(timeout);
        utterance = null;
        text = null;
        if (engine != null) try { engine.stop(); } catch (RuntimeException ignored) {}
        if (focus != null) {
            AudioFocusRequest held = focus;
            focus = null;
            try { audio.abandonAudioFocusRequest(held); } catch (RuntimeException ignored) {}
        }
    }

    void close() {
        stop();
        if (engine != null) try { engine.shutdown(); } catch (RuntimeException ignored) {}
        engine = null;
    }
}
