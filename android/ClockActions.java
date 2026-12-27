package org.flexscript.collie;

import android.app.Activity;
import android.app.TimePickerDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.os.Bundle;
import android.os.SystemClock;
import android.provider.AlarmClock;
import android.speech.RecognizerIntent;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZonedDateTime;
import java.util.ArrayList;
import org.json.JSONException;
import org.json.JSONObject;

/** One transient Clock card. Only new user input or an explicit card action
 * may dispatch an intent. Rendering, activity restoration and model output cannot. */
final class ClockActions {
    private static final int SPEECH = 7401;
    private final MainActivity host;
    private AlarmDraft alarm;
    private int seconds, thread, generation;
    private String request = "";
    private boolean sent;

    // Keep an outstanding recording in memory only. Android may return the
    // result before onResume or before Collie has regained window focus.
    private int voiceThread = -1;
    private String voiceText;
    private long voiceTime;

    ClockActions(MainActivity host) { this.host = host; }

    private boolean foreground() {
        return !host.platformClosed() && host.hardwareResumed && host.hasWindowFocus()
            && !host.selfUi.usingCustomUi() && !host.miniApps.isRunning();
    }

    boolean offer(String text, int lane) {
        if (!foreground()) return false;
        int length = ClockText.timerSeconds(text);
        AlarmDraft candidate = length == 0 ? AlarmDraft.parse(text, lane, ZonedDateTime.now()) : null;
        if (candidate == null && length == 0) return false;
        replace(candidate, length, lane, text);
        dispatch();
        return true;
    }

    private void replace(AlarmDraft next, int duration, int lane, String text) {
        alarm = next;
        seconds = duration;
        thread = lane;
        request = text;
        sent = false;
        generation++;
    }

    void clear() {
        replace(null, 0, 0, "");
        voiceText = null;
        voiceThread = -1;
    }

    void publish() {
        if (host.platformClosed()) return;
        try {
            JSONObject view = new JSONObject();
            if (alarm != null || seconds > 0) {
                ZonedDateTime now = ZonedDateTime.now();
                view.put("id", generation).put("thread", thread).put("request", request)
                    .put("timer", seconds).put("sent", sent)
                    .put("time", alarm == null ? ClockText.duration(seconds) : alarm.clockText())
                    .put("day", alarm == null ? "Duration" : alarm.dayText(now) + " · Once")
                    .put("issue", alarm == null ? "" : alarm.issue(now));
            }
            host.clockCard(view);
        } catch (JSONException error) { throw new IllegalStateException(error); }
    }

    void save(Bundle out) {
        if (alarm == null && seconds == 0) return;
        Bundle b = new Bundle();
        b.putString("text", request);
        b.putInt("thread", thread);
        b.putInt("seconds", seconds);
        b.putBoolean("sent", sent);
        if (alarm != null) {
            b.putString("time", alarm.clockText());
            b.putString("day", alarm.date.toString());
            b.putString("zone", alarm.zone);
            b.putBoolean("fixed", alarm.fixedDay);
            b.putBoolean("ambiguous", alarm.ambiguous);
        }
        out.putBundle("clock_draft", b);
    }

    void restore(Bundle state) {
        Bundle b = state.getBundle("clock_draft");
        if (b == null) return;
        request = b.getString("text", "");
        thread = b.getInt("thread");
        seconds = b.getInt("seconds");
        sent = b.getBoolean("sent");
        alarm = seconds > 0 ? null : new AlarmDraft(request, thread, LocalTime.parse(b.getString("time")),
            LocalDate.parse(b.getString("day")), b.getString("zone"), b.getBoolean("fixed"), sent,
            b.getBoolean("ambiguous"));
        generation++;
        publish();
    }

    private void listen(int lane) {
        if (voiceThread != -1) return;
        voiceThread = lane;
        try {
            host.startActivityForResult(new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_PROMPT, "Say an alarm, a timer, or a message")
                .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1), SPEECH);
        } catch (ActivityNotFoundException | SecurityException error) {
            voiceThread = -1;
            host.showNotice("No speech recognizer is available. You can type an alarm or timer in chat.");
        }
    }

    boolean result(int code, int resultCode, Intent data) {
        if (code != SPEECH) return false;
        if (voiceThread == -1 || voiceText != null) return true;
        ArrayList<String> results = resultCode == Activity.RESULT_OK && data != null
            ? data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS) : null;
        String text = results == null || results.isEmpty() ? null : results.get(0);
        if (text == null || text.trim().isEmpty() || text.length() > 4096) {
            voiceThread = -1;
            return true;
        }
        voiceText = text.trim();
        voiceTime = SystemClock.elapsedRealtime();
        resumeVoice();
        return true;
    }

    void resumeVoice() {
        if (voiceText == null || !host.hardwareResumed || !host.hasWindowFocus()) return;
        String text = voiceText;
        int lane = voiceThread;
        voiceThread = -1;
        voiceText = null;
        if (SystemClock.elapsedRealtime() - voiceTime <= 15000 && foreground())
            host.voiceResult(text, lane);
    }

    private void dispatch() {
        if (sent || !foreground() || (alarm == null && seconds == 0)) return;
        if (alarm != null && !alarm.issue(ZonedDateTime.now()).isEmpty()) { publish(); return; }
        Intent intent = alarm == null
            ? new Intent(AlarmClock.ACTION_SET_TIMER).putExtra(AlarmClock.EXTRA_LENGTH, seconds)
            : new Intent(AlarmClock.ACTION_SET_ALARM)
                .putExtra(AlarmClock.EXTRA_HOUR, alarm.time.getHour())
                .putExtra(AlarmClock.EXTRA_MINUTES, alarm.time.getMinute());
        try {
            host.startActivity(intent.putExtra(AlarmClock.EXTRA_MESSAGE, "Collie")
                .putExtra(AlarmClock.EXTRA_SKIP_UI, true));
            sent = true;
            if (alarm != null) alarm = alarm.handedOff();
            generation++;
            publish();
        } catch (ActivityNotFoundException | SecurityException error) {
            publish();
            host.showNotice("Clock couldn’t take this request. Check your Clock app and try again.");
        }
    }

    // Show an editable draft only. Creating the alarm still needs an
    // explicit user action on the card or a recognized composer request.
    void newDraft(int lane) {
        replace(AlarmDraft.parse("/alarm 07:30", lane, ZonedDateTime.now()), 0, lane, "");
        publish();
    }

    void handle(JSONObject command, JSONObject tap, boolean stock) {
        String kind = command.optString("kind");
        if (!stock || !foreground() || tap == null ||
            !"click".equals(tap.optString("type")) || !kind.equals(tap.optString("action")) ||
            !kind.equals(tap.optString("key"))) return;
        if ("clock_voice".equals(kind)) { listen(command.optInt("thread")); return; }
        if ("clock_new".equals(kind)) {
            newDraft(command.optInt("thread"));
            return;
        }
        if ((alarm == null && seconds == 0) || tap.optInt("action_id") != generation ||
            command.optInt("id") != generation) return;
        if ("clock_close".equals(kind)) { clear(); publish(); return; }
        if ("clock_edit".equals(kind) && !sent && alarm != null) {
            AlarmDraft current = alarm;
            new TimePickerDialog(host, (picker, h, m) -> {
                if (alarm != current) return;
                replace(current.edit(h, m, ZonedDateTime.now()), 0, thread, request);
                publish();
            }, current.time.getHour(), current.time.getMinute(), true).show();
        } else if ("clock_set".equals(kind)) {
            dispatch();
        } else if ("clock_show".equals(kind)) {
            try { host.startActivity(new Intent(seconds > 0 ? AlarmClock.ACTION_SHOW_TIMERS : AlarmClock.ACTION_SHOW_ALARMS)); }
            catch (ActivityNotFoundException | SecurityException error) {
                host.showNotice("Open the Clock app on your phone to manage alarms and timers.");
            }
        }
    }
}
