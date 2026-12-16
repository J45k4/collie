package org.flexscript.collie;

import android.content.Context;
import android.os.SystemClock;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.Collections;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import javax.net.ssl.*;
import org.json.JSONObject;
import org.webrtc.*;

/** Receive-only WebRTC adapter. The stock Flexscript reducer selects the
 * endpoint, constructs the request and validates the incoming offer. */
final class StreamPeer extends Thread implements PeerConnection.Observer {
    interface Listener {
        boolean allowOffer(String sdp, boolean audio) throws Exception;
        void state(StreamPeer peer, String error);
    }

    private static boolean initialized;
    static synchronized void initialize(Context context) {
        if (initialized) return;
        PeerConnectionFactory.initialize(PeerConnectionFactory.InitializationOptions
            .builder(context.getApplicationContext()).createInitializationOptions());
        initialized = true;
    }

    private final Context context;
    private final JSONObject target;
    private final StreamSurface surface;
    private final Listener listener;
    private final CountDownLatch gathered = new CountDownLatch(1);
    private final AtomicBoolean live = new AtomicBoolean();
    private final Socket raw = new Socket();
    private volatile boolean stopped;
    private volatile long lastFrame, audioPackets;
    final boolean audio;

    StreamPeer(Context context, JSONObject target, StreamSurface surface, Listener listener) {
        super("Collie WebRTC receiver");
        this.context = context.getApplicationContext();
        this.target = target;
        this.surface = surface;
        this.listener = listener;
        audio = target.optBoolean("audio");
    }

    private void closeSocket() {
        try { raw.close(); } catch (IOException ignored) {}
    }
    void cancel() {
        stopped = true;
        closeSocket();
        interrupt();
    }

    private static SSLSocketFactory pinned(String hex) throws Exception {
        byte[] pin = new byte[32];
        for (int i = 0; i < pin.length; ++i) pin[i] = (byte)Integer.parseInt(hex.substring(i*2, i*2+2), 16);
        SSLContext ssl = SSLContext.getInstance("TLS");
        ssl.init(null, new TrustManager[]{new X509TrustManager() {
            public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
            public void checkClientTrusted(X509Certificate[] chain, String type) throws CertificateException {
                throw new CertificateException();
            }
            public void checkServerTrusted(X509Certificate[] chain, String type) throws CertificateException {
                if (chain == null || chain.length == 0) throw new CertificateException();
                chain[0].checkValidity();
                try {
                    byte[] digest = MessageDigest.getInstance("SHA-256").digest(chain[0].getEncoded());
                    if (!MessageDigest.isEqual(pin, digest)) throw new CertificateException();
                } catch (java.security.NoSuchAlgorithmException e) { throw new CertificateException(e); }
            }
        }}, null);
        return ssl.getSocketFactory();
    }

    private static void send(DataOutputStream out, String text) throws IOException {
        byte[] data = text.getBytes(StandardCharsets.UTF_8);
        if (data.length < 1 || data.length > 32768) throw new IOException();
        out.writeInt(data.length);
        out.write(data);
        out.flush();
    }
    private static String read(DataInputStream in) throws IOException {
        int n = in.readInt();
        if (n < 1 || n > 32768) throw new IOException();
        byte[] data = new byte[n];
        in.readFully(data);
        String s = new String(data, StandardCharsets.UTF_8);
        if (s.indexOf('\0') >= 0) throw new IOException();
        return s;
    }

    // Never block a native WebRTC callback or dispose from its signaling thread.
    private static final class Sdp implements SdpObserver {
        private final CountDownLatch done = new CountDownLatch(1);
        private SessionDescription answer;
        private boolean ok;
        public void onCreateSuccess(SessionDescription result) { answer = result; onSetSuccess(); }
        public void onSetSuccess() { ok = true; done.countDown(); }
        public void onCreateFailure(String error) { done.countDown(); }
        public void onSetFailure(String error) { done.countDown(); }
        SessionDescription await() throws Exception {
            if (!done.await(6, TimeUnit.SECONDS) || !ok) throw new IOException();
            return answer;
        }
    }

    private void frame() {
        lastFrame = SystemClock.elapsedRealtime();
        if (!stopped && live.compareAndSet(false, true)) listener.state(this, null);
    }

    private void receive(PeerConnection pc, SSLSocket socket, String offer,
                         DataInputStream in, DataOutputStream out) throws Exception {
        pc.setAudioRecording(false);
        pc.setAudioPlayout(audio);
        Sdp remote = new Sdp();
        pc.setRemoteDescription(remote, new SessionDescription(SessionDescription.Type.OFFER, offer));
        remote.await();
        Sdp answer = new Sdp();
        pc.createAnswer(answer, new MediaConstraints());
        Sdp local = new Sdp();
        pc.setLocalDescription(local, answer.await());
        local.await();
        if (!gathered.await(6, TimeUnit.SECONDS) || stopped) throw new IOException();
        MediaStreamTrack track = pc.getReceivers().get(0).track();
        VideoSink video = sample -> {
            if (!stopped && surface != null) { surface.onFrame(sample); frame(); }
        };
        if (!audio) ((VideoTrack)track).addSink(video);
        try {
            send(out, pc.getLocalDescription().description);
            if (!"ok".equals(read(in))) throw new IOException();
            socket.setSoTimeout(1000);
            lastFrame = SystemClock.elapsedRealtime();
            while (!stopped && SystemClock.elapsedRealtime() - lastFrame < 14000) {
                try { in.read(); break; } catch (SocketTimeoutException expected) {
                    // Android may synthesize silent playout before ICE connects.
                    // Only incoming RTP counts as live audio, even for silence.
                    if (audio) pc.getStats(report -> {
                        for (RTCStats item : report.getStatsMap().values()) {
                            if (!"inbound-rtp".equals(item.getType())) continue;
                            Object received = item.getMembers().get("packetsReceived");
                            if (received instanceof Number && ((Number)received).longValue() > audioPackets) {
                                audioPackets = ((Number)received).longValue();
                                frame();
                            }
                        }
                    });
                }
            }
        } finally {
            if (!audio) ((VideoTrack)track).removeSink(video);
        }
    }

    @Override public void run() {
        String failure = "Cannot reach this device. Check the publisher and network.";
        PeerConnectionFactory factory = null;
        PeerConnection pc = null;
        try {
            String host = target.getString("host");
            int port = target.getInt("port");
            raw.connect(new InetSocketAddress(host, port), 6000);
            raw.setSoTimeout(15000);
            failure = "The device certificate could not be verified. Pair again.";
            try (SSLSocket socket = (SSLSocket)pinned(target.getString("pin")).createSocket(raw, host, port, true)) {
                socket.startHandshake();
                failure = "Could not open this feed. Check the pairing and source.";
                DataInputStream in = new DataInputStream(socket.getInputStream());
                DataOutputStream out = new DataOutputStream(socket.getOutputStream());
                send(out, target.getString("hello"));
                target.remove("hello");
                String offer = read(in);
                if (stopped || !listener.allowOffer(offer, audio)) throw new IOException();
                initialize(context);
                // This is a one-shot, host-only ICE exchange. Enumerate the
                // current interfaces for each connection. The shared Android
                // NetworkMonitor can return zero candidates after its last
                // observer is removed and a new peer immediately subscribes.
                PeerConnectionFactory.Options options = new PeerConnectionFactory.Options();
                options.disableNetworkMonitor = true;
                factory = PeerConnectionFactory.builder().setOptions(options)
                    .setVideoDecoderFactory(new DefaultVideoDecoderFactory(null)).createPeerConnectionFactory();
                PeerConnection.RTCConfiguration config = new PeerConnection.RTCConfiguration(Collections.emptyList());
                config.sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN;
                config.tcpCandidatePolicy = PeerConnection.TcpCandidatePolicy.DISABLED;
                pc = factory.createPeerConnection(config, this);
                if (pc == null) throw new IOException();
                failure = "No media received. Check the source and UDP connection.";
                receive(pc, socket, offer, in, out);
            }
        } catch (Exception | LinkageError ignored) {
            // Never forward certificate, SDP, tokens or library errors into UI state.
        } finally {
            closeSocket();
            if (pc != null) pc.dispose();
            if (factory != null) factory.dispose();
            if (!stopped) listener.state(this, live.get() ? "Feed disconnected." : failure);
        }
    }

    public void onIceGatheringChange(PeerConnection.IceGatheringState state) {
        if (state == PeerConnection.IceGatheringState.COMPLETE) gathered.countDown();
    }
    public void onConnectionChange(PeerConnection.PeerConnectionState state) {
        if (state == PeerConnection.PeerConnectionState.FAILED || state == PeerConnection.PeerConnectionState.CLOSED) closeSocket();
    }
    public void onSignalingChange(PeerConnection.SignalingState state) {}
    public void onIceConnectionChange(PeerConnection.IceConnectionState state) {}
    public void onIceConnectionReceivingChange(boolean receiving) {}
    public void onIceCandidate(IceCandidate candidate) {}
    public void onIceCandidatesRemoved(IceCandidate[] candidates) {}
    public void onAddStream(MediaStream stream) {}
    public void onRemoveStream(MediaStream stream) {}
    public void onDataChannel(DataChannel data) { data.close(); }
    public void onRenegotiationNeeded() {}
}
