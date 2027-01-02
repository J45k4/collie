package org.flexscript.collie;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.json.JSONArray;
import org.json.JSONObject;
import org.webrtc.*;
import org.webrtc.audio.JavaAudioDeviceModule;

/** Audio and ordered control travel over the same authenticated WebRTC peer.
 * The native callbacks only copy events. One worker owns all native handles. */
final class LivePeer extends Thread implements PeerConnection.Observer, DataChannel.Observer,
        JavaAudioDeviceModule.AudioRecordErrorCallback, JavaAudioDeviceModule.AudioTrackErrorCallback {
    interface Listener {
        void event(String wire);
        void failed(String reason);
    }
    interface Signal {
        String exchange(JSONObject offer) throws Exception;
        void cancel();
    }
    private final Context context;
    private final Signal signal;
    private final Listener listener;
    private final JSONArray recent;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ArrayBlockingQueue<String> outbound = new ArrayBlockingQueue<>(16);
    private final AtomicInteger incoming = new AtomicInteger();
    private final JavaAudioDeviceModule.Builder builder;
    private JavaAudioDeviceModule audio;
    private boolean microphoneMuted, speakerMuted;
    private volatile boolean stopped, failed, ready, muted;
    private volatile long disconnected;

    LivePeer(Context context, Signal signal, JSONArray recent, Listener listener,
             JavaAudioDeviceModule.Builder builder) {
        super("Collie live voice");
        this.context = context.getApplicationContext();
        this.signal = signal;
        this.recent = recent;
        this.listener = listener;
        this.builder = builder;
    }

    void startAudio(boolean muted) {
        this.muted = muted;
        ready = true;
        outbound.offer("");
    }
    void mute(boolean value) {
        muted = value;
        if (value) applyMute(false, true);
        outbound.offer("");
    }
    void send(JSONObject event) {
        if (!stopped && !outbound.offer(event.toString())) fault();
    }
    void cancel() {
        stopped = true;
        silence();
        interrupt();
        signal.cancel();
    }
    // Keep cancellation and mute immediate even when the owner is in a
    // blocking connection step. Only the owner may start playout or capture.
    private synchronized void applyMute(boolean recording, boolean playing) {
        if (audio == null) return;
        boolean quiet = stopped || failed || !ready;
        boolean mic = quiet || !recording || muted;
        boolean speaker = quiet || !playing;
        if (microphoneMuted != mic) {
            audio.setMicrophoneMute(mic);
            microphoneMuted = mic;
        }
        if (speakerMuted != speaker) {
            audio.setSpeakerMute(speaker);
            speakerMuted = speaker;
        }
    }
    private void silence() { applyMute(false, false); }
    private void fault() {
        if (!stopped) {
            failed = true;
            silence();
            outbound.offer("");
        }
    }
    private void check() throws IOException {
        if (failed || stopped || isInterrupted()) throw new IOException();
    }
    private static void write(DataChannel channel, String wire) throws IOException {
        if (channel.state() != DataChannel.State.OPEN || channel.bufferedAmount() > 65536 ||
                !channel.send(new DataChannel.Buffer(ByteBuffer.wrap(wire.getBytes(StandardCharsets.UTF_8)), false)))
            throw new IOException();
    }

    private void connect(PeerConnection pc) throws Exception {
        StreamPeer.Sdp create = new StreamPeer.Sdp();
        pc.createOffer(create, new MediaConstraints());
        SessionDescription offer = create.await();
        StreamPeer.Sdp local = new StreamPeer.Sdp();
        pc.setLocalDescription(local, offer);
        local.await();
        check();
        // The server provides ICE candidates. The original offer does not
        // need to reveal the addresses of the phone's local interfaces.
        JSONObject input = MainActivity.stockUiCall(new JSONObject().put("action", "live_offer")
            .put("sdp", offer.description).put("recent", recent));
        String answer = signal.exchange(input);
        check();
        if (!MainActivity.stockUiCall(new JSONObject().put("action", "live_answer").put("sdp", answer))
                .optBoolean("allowed")) throw new IOException();
        StreamPeer.Sdp remote = new StreamPeer.Sdp();
        pc.setRemoteDescription(remote, new SessionDescription(SessionDescription.Type.ANSWER, answer));
        remote.await();
    }

    private void pump(PeerConnection pc, AudioTrack mic, DataChannel dc) throws Exception {
        long deadline = SystemClock.elapsedRealtime() + 12000;
        boolean playing = false, recording = false;
        while (!stopped) {
            check();
            long now = SystemClock.elapsedRealtime(), lost = disconnected;
            if ((!ready && now > deadline) || (lost != 0 && now - lost > 4000) ||
                    dc.state() == DataChannel.State.CLOSED || dc.state() == DataChannel.State.CLOSING)
                throw new IOException();
            if (ready && !playing) {
                pc.setAudioPlayout(true);
                playing = true;
            }
            boolean enable = ready && !muted && !stopped && !failed;
            if (enable != recording) {
                mic.setEnabled(enable);
                pc.setAudioRecording(enable);
                recording = enable;
            }
            applyMute(recording, playing);
            String next = outbound.poll(250, TimeUnit.MILLISECONDS);
            if (next != null && !next.isEmpty() && !stopped) write(dc, next);
        }
    }

    @Override public void run() {
        String reason = "Couldn’t connect";
        PeerConnectionFactory factory = null;
        PeerConnection pc = null;
        AudioSource source = null;
        AudioTrack mic = null;
        DataChannel dc = null;
        AudioManager manager = context.getSystemService(AudioManager.class);
        AudioFocusRequest focus = null;
        int previous = AudioManager.MODE_NORMAL;
        boolean focused = false, changedMode = false;
        try {
            check();
            StreamPeer.initialize(context);
            AudioAttributes attributes = new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build();
            JavaAudioDeviceModule.Builder devices = builder == null ? JavaAudioDeviceModule.builder(context) : builder;
            JavaAudioDeviceModule module = devices.setAudioAttributes(attributes).setAudioRecordErrorCallback(this)
                .setAudioTrackErrorCallback(this).setEnableVolumeLogger(false).createAudioDeviceModule();
            synchronized (this) { audio = module; silence(); }
            PeerConnectionFactory.Options options = new PeerConnectionFactory.Options();
            options.disableNetworkMonitor = true;
            factory = PeerConnectionFactory.builder().setOptions(options).setAudioDeviceModule(module)
                .createPeerConnectionFactory();
            PeerConnection.RTCConfiguration config = new PeerConnection.RTCConfiguration(Collections.emptyList());
            config.sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN;
            pc = factory.createPeerConnection(config, this);
            if (pc == null) throw new IOException();
            pc.setAudioRecording(false);
            pc.setAudioPlayout(false);
            source = factory.createAudioSource(new MediaConstraints());
            mic = factory.createAudioTrack("voice", source);
            mic.setEnabled(false);
            pc.addTrack(mic, Collections.singletonList("call"));
            dc = pc.createDataChannel("oai-events", new DataChannel.Init());
            if (dc == null) throw new IOException();
            dc.registerObserver(this);
            connect(pc);
            check();
            reason = "Audio unavailable";
            focus = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes).setOnAudioFocusChangeListener(change -> {
                    if (change < 0) fault();
                }, main).build();
            if (manager == null || manager.requestAudioFocus(focus) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
                throw new IOException();
            focused = true;
            previous = manager.getMode();
            if (previous == AudioManager.MODE_IN_CALL) throw new IOException();
            if (previous == AudioManager.MODE_NORMAL) {
                manager.setMode(AudioManager.MODE_IN_COMMUNICATION);
                changedMode = true;
            }
            reason = "Connection lost";
            pump(pc, mic, dc);
        } catch (ModelClient.Rejected e) {
            reason = e.status == 401 ? "Sign in again" : e.status == 429 ? "Voice limit reached" : "Voice unavailable";
        } catch (DesktopAccounts.Problem e) {
            reason = e.voiceHint;
        } catch (Exception | LinkageError ignored) {
            // Never put network diagnostics, ICE secrets or event contents on screen.
        } finally {
            Thread.interrupted();
            failed = true;
            silence();
            if (dc != null) {
                dc.unregisterObserver();
                try { write(dc, "{\"type\":\"session.close\"}"); } catch (Exception ignored) {}
                dc.close();
                dc.dispose();
            }
            if (pc != null) pc.dispose();
            if (mic != null) mic.dispose();
            if (source != null) source.dispose();
            if (factory != null) factory.dispose();
            JavaAudioDeviceModule module;
            synchronized (this) { module = audio; audio = null; }
            if (module != null) module.release();
            if (changedMode && manager.getMode() == AudioManager.MODE_IN_COMMUNICATION) manager.setMode(previous);
            if (focused) manager.abandonAudioFocusRequest(focus);
            final String message = reason;
            main.post(() -> { if (!stopped) listener.failed(message); });
        }
    }

    public void onMessage(DataChannel.Buffer buffer) {
        if (stopped || failed || buffer.binary) return;
        if (buffer.data.remaining() > 65536 || incoming.incrementAndGet() > 128) { fault(); return; }
        String wire = StandardCharsets.UTF_8.decode(buffer.data).toString();
        main.post(() -> {
            incoming.decrementAndGet();
            if (!stopped && !failed) listener.event(wire);
        });
    }
    public void onConnectionChange(PeerConnection.PeerConnectionState state) {
        if (state == PeerConnection.PeerConnectionState.CONNECTED) disconnected = 0;
        if (state == PeerConnection.PeerConnectionState.DISCONNECTED) disconnected = SystemClock.elapsedRealtime();
        if (state == PeerConnection.PeerConnectionState.FAILED || state == PeerConnection.PeerConnectionState.CLOSED) fault();
    }
    public void onWebRtcAudioRecordInitError(String e) { fault(); }
    public void onWebRtcAudioRecordStartError(JavaAudioDeviceModule.AudioRecordStartErrorCode c, String e) { fault(); }
    public void onWebRtcAudioRecordError(String e) { fault(); }
    public void onWebRtcAudioTrackInitError(String e) { fault(); }
    public void onWebRtcAudioTrackStartError(JavaAudioDeviceModule.AudioTrackStartErrorCode c, String e) { fault(); }
    public void onWebRtcAudioTrackError(String e) { fault(); }
    public void onStateChange() { outbound.offer(""); }
    public void onBufferedAmountChange(long before) {}
    public void onIceGatheringChange(PeerConnection.IceGatheringState s) {}
    public void onSignalingChange(PeerConnection.SignalingState s) {}
    public void onIceConnectionChange(PeerConnection.IceConnectionState s) {}
    public void onIceConnectionReceivingChange(boolean receiving) {}
    public void onIceCandidate(IceCandidate candidate) {}
    public void onIceCandidatesRemoved(IceCandidate[] candidates) {}
    public void onAddStream(MediaStream stream) {}
    public void onRemoveStream(MediaStream stream) {}
    public void onDataChannel(DataChannel data) { data.close(); }
    public void onRenegotiationNeeded() {}
}
