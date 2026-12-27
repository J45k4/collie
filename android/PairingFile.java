package org.flexscript.collie;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.security.KeyStore;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Atomic, opt-out-of-backup storage. Each capability has a distinct Keystore key. */
final class PairingFile {
    private final String alias;
    private final AtomicFile file;

    PairingFile(Context context, String alias, String filename) {
        this.alias = alias;
        file = new AtomicFile(new File(context.getNoBackupFilesDir(), filename));
    }

    private static KeyStore store() throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        return store;
    }

    static byte[] read(InputStream input, int limit) throws IOException {
        byte[] buffer = new byte[limit + 1];
        try (InputStream in = input) {
            if (in == null) throw new IOException("Missing profile");
            int size = 0;
            while (size <= limit) {
                int n = in.read(buffer, size, buffer.length - size);
                if (n == -1) return Arrays.copyOf(buffer, size);
                if (n == 0) break;
                size += n;
            }
            throw new IOException("Invalid profile size");
        } finally {
            Arrays.fill(buffer, (byte) 0);
        }
    }

    boolean exists() { return file.getBaseFile().isFile(); }

    byte[] load(int limit) throws Exception {
        if (!exists()) return null;
        byte[] sealed = read(file.openRead(), limit + 28);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, store().getKey(alias, null), new GCMParameterSpec(128, sealed, 0, 12));
        return cipher.doFinal(sealed, 12, sealed.length - 12);
    }

    void save(byte[] bytes) throws Exception {
        SecretKey key = (SecretKey) store().getKey(alias, null);
        if (key == null) {
            KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
            generator.init(new KeyGenParameterSpec.Builder(alias,
                    KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
            key = generator.generateKey();
        }
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, key);
        byte[] iv = cipher.getIV();
        if (iv.length != 12) throw new IOException("Unsupported GCM nonce");
        FileOutputStream out = file.startWrite();
        try {
            out.write(iv);
            out.write(cipher.doFinal(bytes));
            file.finishWrite(out);
        } catch (Exception e) {
            file.failWrite(out);
            throw e;
        }
    }

    void forget() throws Exception {
        store().deleteEntry(alias);
        file.delete();
    }
}
