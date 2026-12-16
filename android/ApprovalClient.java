package org.flexscript.collie;

import java.io.DataInputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CharsetEncoder;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.Arrays;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;

/** Dedicated client for desktop/admin/remote.h. No chat, HTTP or VM transport. */
final class ApprovalClient {
    static final int POLL = 0, APPROVE = 1, DENY = 2, AUTHENTICATE = 3;
    static final int IDLE = 0, REVIEW = 1, RUNNING = 2, PASSWORD = 3, PHONE = 2;
    static final int MAX_PAIRING = 256;
    private static final int HEADER = 42, MAX_PASSWORD = 255;
    final String host;
    final int port;
    private final SSLContext tls;
    private final byte[] token;
    private volatile SSLSocket live;

    private static byte[] unhex(byte[] file, int at) throws IOException {
        byte[] result = new byte[32];
        for (int i = 0; i < result.length; i++) {
            int a = Character.digit(file[at++] & 255, 16);
            int b = Character.digit(file[at++] & 255, 16);
            if (a < 0 || b < 0) throw new IOException("Invalid pairing key");
            result[i] = (byte) ((a << 4) | b);
        }
        return result;
    }

    private static boolean allowed(String ip) {
        if (ip.equals("127.0.0.1")) return true;
        String[] parts = ip.split("\\.", -1);
        if (parts.length != 4 || !parts[0].equals("100")) return false;
        for (int i = 1; i < parts.length; i++) {
            if (!parts[i].matches("0|[1-9][0-9]{0,2}")) return false;
            int octet = Integer.parseInt(parts[i]);
            if (octet > 255 || (i == 1 && (octet < 64 || octet > 127))) return false;
        }
        return true;
    }

    ApprovalClient(byte[] file) throws IOException, GeneralSecurityException {
        // Keep the pairing token out of immutable strings and exception messages.
        int start = file.length - 130;
        if (start < 1 || file.length > MAX_PAIRING || file[start - 1] != '\n'
                || file[start + 64] != '\n' || file[start + 129] != '\n')
            throw new IOException("Invalid pairing file");
        String[] values = new String(file, 0, start - 1, StandardCharsets.US_ASCII).split("\n", -1);
        if (values.length != 3 || !values[0].equals("COLLIE-APPROVALS-1")
                || !allowed(values[1]) || !values[2].matches("[1-9][0-9]{3,4}"))
            throw new IOException("Invalid pairing address");
        host = values[1];
        port = Integer.parseInt(values[2]);
        if (port < 1024 || port > 65535) throw new IOException("Invalid pairing port");
        final byte[] pin = unhex(file, start);
        tls = SSLContext.getInstance("TLS");
        tls.init(null, new TrustManager[] {new X509TrustManager() {
            @Override public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
            @Override public void checkClientTrusted(X509Certificate[] chain, String type) throws CertificateException {
                throw new CertificateException("Client certificates unsupported");
            }
            @Override public void checkServerTrusted(X509Certificate[] chain, String type) throws CertificateException {
                if (chain == null || chain.length == 0) throw new CertificateException("Missing desktop certificate");
                chain[0].checkValidity();
                try {
                    byte[] digest = MessageDigest.getInstance("SHA-256").digest(chain[0].getEncoded());
                    if (!MessageDigest.isEqual(pin, digest)) throw new CertificateException("Unknown desktop certificate");
                } catch (java.security.NoSuchAlgorithmException e) {
                    throw new CertificateException(e);
                }
            }
        }}, null);
        token = unhex(file, start + 65);
    }

    static final class State {
        final boolean accepted;
        final int phase, owner;
        final long id;
        final String machine, command, reason;
        private static String text(DataInputStream in, int max) throws IOException {
            int size = in.readUnsignedShort();
            if (size > max) throw new IOException("Invalid approval message");
            byte[] data = new byte[size];
            in.readFully(data);
            return new String(data, StandardCharsets.UTF_8);
        }
        State(DataInputStream in) throws IOException {
            accepted = in.readUnsignedByte() == 1;
            phase = in.readUnsignedByte();
            owner = in.readUnsignedByte();
            id = in.readLong();
            machine = text(in, 256);
            command = text(in, 1700);
            reason = text(in, 180);
            if (phase > PASSWORD || owner > PHONE || (phase != IDLE && (id <= 0 || command.isEmpty())))
                throw new IOException("Invalid approval status");
        }
    }

    // Encode from the editable field without ever calling toString on it.
    static byte[] request(int action, long challenge, CharSequence password) {
        byte[] bytes = new byte[HEADER + MAX_PASSWORD];
        ByteBuffer b = ByteBuffer.wrap(bytes);
        b.position(32);
        b.put((byte) action).putLong(challenge);
        if (action == AUTHENTICATE) {
            b.position(HEADER);
            CharsetEncoder encoder = StandardCharsets.UTF_8.newEncoder();
            boolean ok = password != null && password.length() > 0;
            for (int i = 0; ok && i < password.length(); i++) {
                char c = password.charAt(i);
                if (c == 0 || c == '\n' || c == '\r') ok = false;
            }
            if (!ok || !encoder.encode(CharBuffer.wrap(password), b, true).isUnderflow()
                    || !encoder.flush(b).isUnderflow()) {
                Arrays.fill(bytes, (byte) 0);
                throw new IllegalArgumentException("Use 1–255 UTF-8 bytes on one line");
            }
            bytes[41] = (byte) (b.position() - HEADER);
        }
        return bytes;
    }

    // Each exchange is one request on a fresh pinned connection. Never retry
    // decisions after a network error, even if the response was lost.
    State exchange(byte[] bytes) throws IOException {
        try (SSLSocket socket = (SSLSocket) tls.getSocketFactory().createSocket()) {
            live = socket;
            boolean v13 = Arrays.asList(socket.getSupportedProtocols()).contains("TLSv1.3");
            socket.setEnabledProtocols(v13 ? new String[]{"TLSv1.3", "TLSv1.2"} : new String[]{"TLSv1.2"});
            socket.connect(new InetSocketAddress(host, port), 4000);
            socket.setSoTimeout(6000);
            socket.startHandshake();
            System.arraycopy(token, 0, bytes, 0, token.length);
            socket.getOutputStream().write(bytes);
            Arrays.fill(bytes, (byte) 0);
            return new State(new DataInputStream(socket.getInputStream()));
        } finally {
            live = null;
            Arrays.fill(bytes, (byte) 0);
        }
    }

    void disconnect() {
        SSLSocket socket = live;
        if (socket != null) try { socket.close(); } catch (IOException ignored) {}
    }
    void destroy() {
        disconnect();
        Arrays.fill(token, (byte) 0);
    }
}
