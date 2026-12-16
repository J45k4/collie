package org.flexscript.collie;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONArray;
import org.json.JSONObject;

/** Android document picker, private storage and lifetime for the stock viewer.
 * Only the public rows are ever sent to the normal UI state. */
final class StreamPlayback implements StreamPeer.Listener {
    private static final int PICK = 8971;
    private final MainActivity host;
    private final CollieUi ui;
    private final PairingFile file;
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final StreamPeer[] peers = new StreamPeer[2];
    private final int[] generation = new int[2];
    private JSONArray rows = new JSONArray();
    private String session = "";
    private boolean picking, visible, closed;
    private String saved = ""; // accessed only on io

    StreamPlayback(MainActivity host, CollieUi ui) {
        this.host = host;
        this.ui = ui;
        file = new PairingFile(host, "collie.streams.v1", "stream-pairings");
        catalog(null, "");
    }

    private static String decode(byte[] bytes) throws Exception {
        try {
            return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
        } finally { Arrays.fill(bytes, (byte)0); }
    }

    private void catalog(Uri uri, String forget) {
        io.execute(() -> {
            try {
                byte[] bytes = file.load(65536);
                String previous = bytes == null ? "" : decode(bytes);
                JSONObject request = CollieUi.object("saved", previous).put("forget", forget);
                if (uri != null) {
                    String text = decode(PairingFile.read(host.getContentResolver().openInputStream(uri), 8192));
                    if (text.isEmpty() || text.indexOf('\0') >= 0) throw new IllegalArgumentException();
                    request.put("text", text);
                }
                JSONObject result = host.streamCall(request);
                String next = result.getJSONArray("profiles").toString();
                if (uri != null || !forget.isEmpty()) {
                    if (result.getJSONArray("profiles").length() == 0) file.forget();
                    else {
                        byte[] encoded = next.getBytes(StandardCharsets.UTF_8);
                        try { file.save(encoded); } finally { Arrays.fill(encoded, (byte)0); }
                    }
                }
                saved = next;
                JSONArray sources = result.getJSONArray("rows");
                host.runOnUiThread(() -> {
                    if (closed) return;
                    stop();
                    rows = sources;
                    if (!host.selfUi.usingCustomUi()) ui.update(CollieUi.object("media_sources", rows));
                });
            } catch (Exception failed) {
                host.runOnUiThread(() -> error("Could not read the pairing. Choose a viewer.colliestream file. Up to four devices can be paired."));
            }
        });
    }

    JSONArray sources() { return rows; }

    private void error(String text) {
        if (!closed && !host.selfUi.usingCustomUi()) ui.update(CollieUi.object("media_error", text));
    }

    boolean result(int request, int code, Intent data) {
        if (request != PICK) return false;
        boolean expected = picking;
        picking = false;
        if (expected && !closed && !host.selfUi.usingCustomUi() && code == Activity.RESULT_OK &&
            data != null && data.getData() != null && "content".equals(data.getData().getScheme())) {
            catalog(data.getData(), "");
        }
        return true;
    }

    void visibility(boolean stock, JSONObject state) {
        String current = state.optString("session_id");
        boolean shown = stock && "streams".equals(state.optString("mini_open")) && state.optInt("thread_id") == 0
            && state.optString("pending_session_id").isEmpty();
        if (visible && (!shown || !session.equals(current))) pause();
        visible = shown;
        session = current;
    }

    void handle(JSONObject command, JSONObject event) {
        if (!visible || closed || !host.hardwareResumed || event == null || !"click".equals(event.optString("type"))) return;
        String kind = command.optString("kind");
        if (!kind.equals(event.optString("action")) || event.optInt("action_id") != command.optInt("id")) return;
        String key = event.optString("key");
        int id = command.optInt("id");
        if ("media_stop".equals(kind) && "media-stop".equals(key)) { stop(); return; }
        if ("media_pair".equals(kind) && "media-pair".equals(key)) {
            stop();
            try {
                picking = true;
                host.startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), PICK);
            } catch (RuntimeException unavailable) {
                picking = false;
                error("No file picker is available.");
            }
            return;
        }
        JSONObject row = rows.optJSONObject(id-1);
        if (row == null || !row.optString("host").equals(command.optString("host"))) return;
        if ("media_remove".equals(kind) && key.equals("media-remove-"+id)) {
            stop();
            catalog(null, row.optString("host"));
            return;
        }
        int index = "media_audio".equals(kind) ? 1 : 0;
        if (index == 0 && !"media_video".equals(kind)) return;
        if (!key.equals((index == 1 ? "media-audio-" : "media-video-")+id)
                || !row.optString("id").equals(command.optString("source"))) return;
        cancel(index);
        if (command.optInt("selected") != id) return;
        int ticket = generation[index];
        io.execute(() -> {
            try {
                JSONObject target = host.streamCall(CollieUi.object("command",command).put("saved",saved));
                StreamPeer.initialize(host);
                host.runOnUiThread(() -> {
                    if (!current(index,ticket)) return;
                    StreamSurface surface = null;
                    if (index == 0) {
                        if (!(ui.page.widget("media-surface") instanceof StreamSurface)) {
                            failed(index, "Video surface is unavailable."); return;
                        }
                        surface = (StreamSurface)ui.page.widget("media-surface");
                        try { surface.start(); }
                        catch (RuntimeException | LinkageError failure) {
                            failed(index, "Could not initialize the video display."); return;
                        }
                    }
                    StreamPeer peer = new StreamPeer(host,target,surface,this);
                    peers[index] = peer;
                    peer.start();
                });
            } catch (Exception | LinkageError unavailable) {
                host.runOnUiThread(() -> { if (current(index,ticket)) failed(index, "Could not start this feed. Check the pairing."); });
            }
        });
    }

    private boolean current(int index, int ticket) {
        return !closed && visible && host.hardwareResumed && !host.selfUi.usingCustomUi() && generation[index] == ticket;
    }

    @Override public boolean allowOffer(String sdp, boolean audio) throws Exception {
        return host.streamCall(CollieUi.object("sdp",sdp).put("audio",audio)).getBoolean("allowed");
    }
    @Override public void state(StreamPeer peer, String failure) {
        host.runOnUiThread(() -> {
            int index = peer.audio ? 1 : 0;
            if (closed || peers[index] != peer) return;
            if (failure != null) failed(index, failure);
            else ui.update(CollieUi.object(peer.audio ? "media_audio_live" : "media_video_live", 1));
        });
    }
    private void failed(int index, String message) {
        cancel(index);
        ui.update(CollieUi.object(index == 1 ? "media_audio" : "media_video", 0));
        ui.update(CollieUi.object(index == 1 ? "media_audio_live" : "media_video_live", 0));
        error((index == 1 ? "Audio · " : "Video · ") + message);
    }
    private void cancel(int index) {
        generation[index]++;
        StreamPeer old = peers[index];
        peers[index] = null;
        if (old != null) old.cancel();
        if (index == 0 && ui.page.widget("media-surface") instanceof StreamSurface)
            ((StreamSurface)ui.page.widget("media-surface")).clear();
    }
    void stop() { cancel(0); cancel(1); }
    void pause() {
        stop();
        if (visible && !closed) {
            ui.update(CollieUi.object("media_video", 0));
            ui.update(CollieUi.object("media_audio", 0));
            ui.update(CollieUi.object("media_audio_live", 0));
            ui.update(CollieUi.object("media_video_live", 0));
        }
    }
    void close() {
        closed = true;
        stop();
        io.shutdownNow();
    }
}
