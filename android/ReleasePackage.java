package org.flexscript.collie;

import android.content.Context;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.os.Build;
import android.os.SystemClock;
import android.util.AtomicFile;
import java.io.*;
import java.security.MessageDigest;
import java.util.concurrent.TimeUnit;
import java.util.function.IntConsumer;
import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;
import org.json.JSONObject;

/** Private, bounded APK staging. Only the stock Flexscript policy selects URLs. */
final class ReleasePackage {
    // SHA-256 of the certificate on the public GitHub APK. Development and
    // privately signed phones cannot accept this feed as an in-place update.
    private static final String PUBLISHER = "ef00768ce25ec4c05d1098c92ef0fa9dc213441fe8c8589ac6056e8966be640c";
    private static final int MAX_METADATA = 524288;
    private static final OkHttpClient HTTP = new OkHttpClient.Builder()
        .followRedirects(false).followSslRedirects(false)
        .connectTimeout(10, TimeUnit.SECONDS).callTimeout(120, TimeUnit.SECONDS).build();
    private final Context app;
    private final File apk, receipt, temp;

    ReleasePackage(Context app) {
        this.app = app;
        apk = new File(app.getCacheDir(), "collie-update.apk");
        receipt = new File(app.getCacheDir(), "collie-release.json");
        temp = new File(app.getCacheDir(), "collie-incoming.apk");
    }

    private static String hex(byte[] bytes) {
        StringBuilder text = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) text.append(Character.forDigit((b >> 4) & 15, 16)).append(Character.forDigit(b & 15, 16));
        return text.toString();
    }

    @SuppressWarnings("deprecation")
    private static int flags() {
        return Build.VERSION.SDK_INT >= 28 ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
    }
    @SuppressWarnings("deprecation")
    private static long code(PackageInfo info) {
        return Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
    }
    @SuppressWarnings("deprecation")
    private static boolean published(PackageInfo info) throws Exception {
        if (Build.VERSION.SDK_INT >= 28 && info.signingInfo == null) return false;
        Signature[] signers = Build.VERSION.SDK_INT >= 28
            ? info.signingInfo.getApkContentsSigners() : info.signatures;
        return signers != null && signers.length == 1 &&
            PUBLISHER.equals(hex(MessageDigest.getInstance("SHA-256").digest(signers[0].toByteArray())));
    }
    private PackageInfo installed() throws Exception {
        return app.getPackageManager().getPackageInfo(app.getPackageName(), flags());
    }
    boolean compatible() throws Exception { return published(installed()); }

    private void verifyPackage(File file, JSONObject offer) throws Exception {
        PackageInfo here = installed();
        PackageInfo next = app.getPackageManager().getPackageArchiveInfo(file.getPath(), flags());
        if (next == null || !here.packageName.equals(next.packageName) ||
            !offer.getString("version").equals(next.versionName) || code(next) <= code(here) ||
            next.applicationInfo == null || next.applicationInfo.minSdkVersion > Build.VERSION.SDK_INT ||
            !published(here) || !published(next)) throw new IOException("Incompatible APK");
    }

    // Hash exactly the bytes written, including the final transfer into Android's session.
    private static void transfer(InputStream input, OutputStream output, JSONObject offer, IntConsumer received) throws Exception {
        int size = offer.getInt("size"), left = size;
        long next = SystemClock.elapsedRealtime() + 200;
        MessageDigest sha = MessageDigest.getInstance("SHA-256");
        byte[] buffer = new byte[65536];
        for (int n; (n = input.read(buffer)) != -1;) {
            if (n > left) throw new IOException("Oversized download");
            sha.update(buffer, 0, n);
            if (output != null) output.write(buffer, 0, n);
            left -= n;
            if (received != null && (left == 0 || SystemClock.elapsedRealtime() >= next)) {
                received.accept(size - left);
                next = SystemClock.elapsedRealtime() + 200;
            }
        }
        if (left != 0 || !hex(sha.digest()).equals(offer.getString("sha256")))
            throw new IOException("APK checksum mismatch");
    }

    void copyVerified(JSONObject offer, OutputStream output) throws Exception {
        if (!apk.isFile() || apk.length() != offer.getInt("size")) throw new IOException("Missing download");
        verifyPackage(apk, offer);
        try (FileInputStream input = new FileInputStream(apk)) { transfer(input, output, offer, null); }
    }

    private static Response get(String address, boolean asset) throws IOException {
        HttpUrl url = HttpUrl.get(address);
        for (int redirects = 0; redirects <= 3; redirects++) {
            if (url == null || !url.isHttps() || url.port() != 443 || !url.username().isEmpty() || !url.password().isEmpty())
                throw new IOException("Invalid update URL");
            String host = url.host();
            if (!(asset ? host.equals("github.com") || host.equals("release-assets.githubusercontent.com") ||
                    host.equals("objects.githubusercontent.com") : host.equals("api.github.com")))
                throw new IOException("Unexpected update host");
            Request request = new Request.Builder().url(url).header("User-Agent","Collie-Android")
                .header("Accept-Encoding", "identity").build();
            Response response = HTTP.newCall(request).execute();
            if (response.code() == 200 && response.body() != null) return response;
            try {
                String location = response.header("Location");
                if (!asset || !response.isRedirect() || location == null) throw new IOException("GitHub download failed");
                url = url.resolve(location);
            } finally { response.close(); }
        }
        throw new IOException("Too many redirects");
    }

    static String latest(String url) throws IOException {
        try (Response response = get(url, false)) {
            return MainActivity.read(response.body().byteStream(), MAX_METADATA);
        }
    }

    static JSONObject select(String metadata) throws Exception {
        if (metadata.indexOf(0) >= 0) throw new IOException("Invalid metadata");
        return MainActivity.stockUiCall(new JSONObject().put("action","release_policy").put("release",metadata));
    }

    JSONObject restore() {
        temp.delete();
        if (apk.isFile()) {
            try {
                JSONObject offer = select(MainActivity.read(new AtomicFile(receipt).openRead(), MAX_METADATA));
                if ("available".equals(offer.optString("phase"))) {
                    copyVerified(offer, null);
                    return offer;
                }
            } catch (Exception ignored) { /* Stale or damaged cache, never offer it. */ }
        }
        clear();
        return null;
    }
    void clear() {
        temp.delete();
        apk.delete();
        new AtomicFile(receipt).delete();
    }

    void download(String metadata, JSONObject offer, IntConsumer received) throws Exception {
        try {
            try (Response response = get(offer.getString("url"), true);
                 FileOutputStream out = new FileOutputStream(temp)) {
                transfer(response.body().byteStream(), out, offer, received);
                out.getFD().sync();
            }
            verifyPackage(temp, offer);
            android.system.Os.rename(temp.getPath(), apk.getPath());
            MainActivity.atomic(receipt, metadata);
        } finally { temp.delete(); }
    }
}
