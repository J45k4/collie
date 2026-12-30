package org.flexscript.collie;

import java.io.FileInputStream;
import java.io.IOException;
import java.net.Proxy;
import java.security.KeyStore;
import java.security.cert.CertificateFactory;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509TrustManager;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.WebSocket;

/** Runnable on the JVM and in the debug APK using app_process. Loopback only. */
public final class CodexSocketChecks {
    private static final String CREATE = "{\"type\":\"response.create\",\"store\":false,\"stream\":true,\"input\":[]}";
    private static final String FOLLOW_UP = CREATE.replace("[]",
        "[{\"type\":\"custom_tool_call_output\",\"call_id\":\"call_1\",\"output\":\"hello\"}]");
    private static String origin;
    private static OkHttpClient client;
    private static WebSocket.Factory factory;
    private static final AtomicInteger upgrades = new AtomicInteger();

    private static void require(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }
    private static Request request(String path, String token) {
        return new Request.Builder().url(origin + path)
            .header("Authorization", "Bearer " + token).header("ChatGPT-Account-ID", "account")
            .header("OpenAI-Beta", "responses_websockets=2026-02-06").build();
    }
    private static boolean start(CodexSocket socket, String path) throws Exception {
        return socket.start(factory, request(path,"synthetic"), "network", CREATE, 4000);
    }
    private static void consume(CodexSocket socket, int id) throws Exception {
        require(socket.next(4000).contains("codex.rate_limits"),"Missing limits");
        require(socket.next(4000).contains("codex.response.metadata"),"Missing metadata");
        require(socket.next(4000).contains("resp_" + id),"Wrong generation");
        require(socket.next(4000).contains("output_text.delta"),"Missing delta");
        require(socket.next(4000).contains("response.completed"),"Missing completed event");
        socket.complete();
    }
    private static void interruptPending(CodexSocket socket, boolean steer) throws Exception {
        require(start(socket,"/cancel"),"Missing socket for interruption");
        socket.next(4000);
        CountDownLatch stopped = new CountDownLatch(1);
        Thread blocked = new Thread(() -> {
            try { socket.next(4000); }
            catch (IOException cancelled) { stopped.countDown(); }
            catch (Exception failure) { throw new AssertionError(failure); }
        });
        blocked.start();
        if (steer) socket.close(); else socket.cancel();
        require(stopped.await(1,TimeUnit.SECONDS),"Interruption blocked on network");
    }
    private static void runChecks() throws Exception {
        try (CodexSocket socket = new CodexSocket()) {
            require(start(socket, "/pair"),"Did not upgrade");
            consume(socket,1);
            require(socket.start(factory,request("/pair","synthetic"),"network",FOLLOW_UP,4000),"Did not reuse");
            consume(socket,2);
            require(upgrades.get()==1,"Opened a second connection");
        }
        try (CodexSocket socket = new CodexSocket()) {
            require(start(socket,"/pair"),"Cannot start route test");
            consume(socket,1);
            require(socket.start(factory,request("/pair","synthetic"),"other",CREATE,4000),"Missing second route");
            consume(socket,1);
            try {
                socket.start(factory,request("/pair","changed"),"other",CREATE,4000);
                throw new AssertionError("Reused credentials");
            } catch (CodexSocket.Rejected e) { require(e.status==401,"Expected 401"); }
        }
        try (CodexSocket socket = new CodexSocket()) {
            int before = upgrades.get();
            require(!start(socket, "/blocked") && !start(socket,"/blocked"),"Upgrade refusal did not allow fallback");
            require(upgrades.get()==before+1,"Retried blocked upgrade during turn");
        }
        try (CodexSocket socket = new CodexSocket()) {
            try {
                start(socket, "/busy");
                throw new AssertionError("Rate limit allowed fallback");
            } catch (CodexSocket.Rejected e) { require(e.status==429,"Expected 429"); }
        }
        for (String path : new String[]{"/drop","/binary","/cancel"}) {
            try (CodexSocket socket = new CodexSocket()) {
                require(start(socket,path),"Unexpected fallback on "+path);
                if (path.equals("/cancel")) socket.next(4000);
                try {
                    socket.next(path.equals("/cancel") ? 50 : 4000);
                    throw new AssertionError("Accepted failed stream");
                } catch (IOException expected) {
                    require(!expected.getMessage().contains("synthetic"),"Leaked credentials");
                }
            }
        }
        try (CodexSocket socket = new CodexSocket()) {
            interruptPending(socket,true);
            require(start(socket,"/pair"),"Steering permanently cancelled the turn");
            consume(socket,1);
        }
        try (CodexSocket socket = new CodexSocket()) {
            interruptPending(socket,false);
            try {
                start(socket,"/pair");
                throw new AssertionError("Cancelled task reopened socket");
            } catch (IOException expected) {}
        }
    }
    public static void main(String[] args) throws Exception {
        origin="wss://127.0.0.1:" + Integer.parseInt(args[0]);
        KeyStore roots=KeyStore.getInstance(KeyStore.getDefaultType());
        roots.load(null,null);
        try(FileInputStream in=new FileInputStream(args[1])) {
            roots.setCertificateEntry("fixture",CertificateFactory.getInstance("X.509").generateCertificate(in));
        }
        TrustManagerFactory trust=TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        trust.init(roots);
        X509TrustManager manager=(X509TrustManager)trust.getTrustManagers()[0];
        SSLContext ssl=SSLContext.getInstance("TLS");
        ssl.init(null,trust.getTrustManagers(),null);
        client=CodexSocket.client(4000).proxy(Proxy.NO_PROXY).sslSocketFactory(ssl.getSocketFactory(),manager).build();
        factory=(request,listener) -> {
            upgrades.incrementAndGet();
            return client.newWebSocket(request,listener);
        };
        try { runChecks(); }
        finally {
            client.dispatcher().executorService().shutdown();
            client.connectionPool().evictAll();
        }
        require(client.dispatcher().executorService().awaitTermination(3, TimeUnit.SECONDS),
            "WebSocket callbacks or readers still active");
        System.out.println("PASS Android CodexSocket reuse, credentials, network changes, failed upgrades, disconnect, binary events, timeout, steering and cancellation");
        // Standalone app_process starts Android binder/runtime threads.
        System.exit(0);
    }
}
