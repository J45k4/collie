package org.flexscript.collie;

import android.content.Context;
import java.io.InputStream;
import java.util.Arrays;

/** Preserve the approval credential's original KeyStore alias and file format. */
final class ApprovalPairing {
    private final PairingFile file;

    ApprovalPairing(Context context) {
        file = new PairingFile(context, "collie.desktop.approvals.v1", "desktop-approvals");
    }

    ApprovalClient load() throws Exception {
        byte[] bytes = file.load(ApprovalClient.MAX_PAIRING);
        if (bytes == null) return null;
        try {
            return new ApprovalClient(bytes);
        } finally {
            Arrays.fill(bytes, (byte) 0);
        }
    }

    ApprovalClient save(InputStream input) throws Exception {
        byte[] bytes = PairingFile.read(input, ApprovalClient.MAX_PAIRING);
        ApprovalClient parsed = null;
        try {
            parsed = new ApprovalClient(bytes);
            file.save(bytes);
            return parsed;
        } catch (Exception error) {
            if (parsed != null) parsed.destroy();
            throw error;
        } finally {
            Arrays.fill(bytes, (byte) 0);
        }
    }

    void forget() throws Exception { file.forget(); }
}
