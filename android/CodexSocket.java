package org.flexscript.collie;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.Objects;
import java.util.concurrent.TimeUnit;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;
import okhttp3.WebSocket;
import okhttp3.WebSocketListener;
import okio.ByteString;

/** One single-flight socket per PlatformTask. Only the task thread runs the engine. */
final class CodexSocket implements AutoCloseable {
    interface BeforeSend { void check() throws Exception; }
    private static final int LIMIT = 8 * 1024 * 1024;
    private static final long IDLE = TimeUnit.SECONDS.toNanos(45);
    private static final OkHttpClient CLIENT = new OkHttpClient.Builder()
        .followRedirects(false).followSslRedirects(false).retryOnConnectionFailure(false)
        .pingInterval(20, TimeUnit.SECONDS).build();

    static OkHttpClient.Builder client(int connectMs) {
        return CLIENT.newBuilder().connectTimeout(connectMs, TimeUnit.MILLISECONDS)
            .readTimeout(connectMs, TimeUnit.MILLISECONDS).writeTimeout(connectMs, TimeUnit.MILLISECONDS);
    }

    static final class Rejected extends IOException {
        final int status;
        Rejected(int status) { super("Codex WebSocket upgrade rejected."); this.status = status; }
    }

    private static final class Channel extends WebSocketListener {
        final Request request;
        final Object route;
        final ArrayDeque<String> events = new ArrayDeque<>();
        WebSocket ws;
        boolean opened, ended, sent;
        int status, bytes;
        long last;
        String error;

        Channel(Request request, Object route) {
            this.request = request;
            this.route = route;
        }
        synchronized boolean reusable(Request next, Object network) {
            return opened && !ended && !sent && events.isEmpty() && System.nanoTime() - last < IDLE
                && request.url().equals(next.url()) && request.headers().equals(next.headers())
                && Objects.equals(route, network);
        }
        @Override public synchronized void onOpen(WebSocket socket, Response response) {
            opened = true;
            notifyAll();
        }
        @Override public synchronized void onFailure(WebSocket socket, Throwable cause, Response response) {
            // HTTP errors may carry private headers/bodies. Only expose the numeric status.
            if (response != null) status = response.code();
            end("Codex WebSocket disconnected before the response completed.");
        }
        @Override public synchronized void onClosing(WebSocket socket, int code, String reason) {
            end("Codex WebSocket closed before the response completed.");
            socket.close(1000, null);
        }
        @Override public synchronized void onClosed(WebSocket socket, int code, String reason) {
            end("Codex WebSocket closed before the response completed.");
        }
        @Override public synchronized void onMessage(WebSocket socket, ByteString data) {
            end("Unexpected binary Codex WebSocket event.");
            socket.cancel();
        }
        @Override public synchronized void onMessage(WebSocket socket, String text) {
            if (ended) return;
            if (!sent || text.isEmpty() || text.indexOf(0) >= 0) {
                end("Unexpected Codex WebSocket event.");
            } else if (text.length() > LIMIT - bytes || (bytes += text.getBytes(StandardCharsets.UTF_8).length) > LIMIT
                       || events.size() >= 8192) {
                end("Codex WebSocket stream exceeds limit.");
            } else {
                events.addLast(text);
                notifyAll();
                return;
            }
            socket.cancel();
        }
        private void end(String message) {
            if (!ended) error = message;
            ended = true;
            notifyAll();
        }
        private boolean await(boolean upgrade, int timeoutMs) throws InterruptedException {
            long until = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs);
            while (!ended && (upgrade ? !opened : events.isEmpty())) {
                long left = until - System.nanoTime();
                if (left <= 0) return false;
                TimeUnit.NANOSECONDS.timedWait(this, left);
            }
            return !ended;
        }
        synchronized boolean start(String payload, int timeoutMs, BeforeSend guard) throws Exception {
            if (!await(true, timeoutMs)) {
                if (status == 401 || status == 429) throw new Rejected(status);
                if (status == 101) throw new IOException("Invalid Codex WebSocket upgrade.");
                return false;
            }
            if (guard != null) guard.check();
            sent = true;
            bytes = 0;
            // From here on even a failed write is ambiguous. Never retry a generation.
            if (!ws.send(payload)) throw new IOException("Cannot send Codex WebSocket request.");
            return true;
        }
        synchronized String next(int timeoutMs) throws Exception {
            await(false, timeoutMs);
            if (!events.isEmpty()) return events.removeFirst();
            throw new IOException(ended ? error : "Codex WebSocket response timed out.");
        }
        synchronized void complete() {
            sent = false;
            last = System.nanoTime();
        }
        synchronized void stop(boolean cancel) {
            end("Cancelled.");
            if (cancel || !opened || sent || !ws.close(1000, null)) ws.cancel();
        }
    }

    private volatile Channel current;
    private boolean cancelled, useHttp;

    // false is the only permission to fall back. It means no create was submitted.
    boolean start(WebSocket.Factory factory, Request request, Object route, String payload, int connectMs)
        throws Exception {
        return start(factory, request, route, payload, connectMs, null);
    }
    boolean start(WebSocket.Factory factory, Request request, Object route, String payload, int connectMs, BeforeSend guard)
        throws Exception {
        Channel active;
        synchronized (this) {
            if (cancelled) throw new IOException("Cancelled.");
            if (useHttp) return false;
            active = current;
            if (active == null || !active.reusable(request, route)) {
                close();
                active = new Channel(request, route);
                active.ws = factory.newWebSocket(request, active);
                current = active;
            }
        }
        if (active.start(payload, connectMs, guard)) return true;
        synchronized (this) {
            close();
            if (cancelled) throw new IOException("Cancelled.");
            useHttp = true;
        }
        return false;
    }
    String next(int timeoutMs) throws Exception {
        Channel active = current;
        if (active == null) throw new IOException("Cancelled.");
        return active.next(timeoutMs);
    }
    void complete() {
        Channel active = current;
        if (active != null) active.complete();
    }
    synchronized void cancel() {
        cancelled = true;
        close();
    }
    @Override public synchronized void close() {
        if (current != null) current.stop(cancelled);
        current = null;
    }
}
