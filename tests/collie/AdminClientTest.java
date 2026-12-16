package org.flexscript.collie;

import static org.flexscript.collie.ApprovalClient.*;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.Arrays;

/** Exercise the Android transport against the native fake-sudo integration test. */
public final class AdminClientTest {
    private static void check(boolean ok) {
        if (!ok) throw new AssertionError();
    }
    private static State send(ApprovalClient client, int action, long id) throws IOException {
        byte[] frame = request(action, id, action == AUTHENTICATE ? "Test-only-P4ss!" : null);
        try {
            return client.exchange(frame);
        } finally {
            check(Arrays.equals(frame, new byte[frame.length]));
        }
    }
    private static State waitFor(ApprovalClient client, int phase) throws Exception {
        long end = System.nanoTime() + 4_000_000_000L;
        do {
            State state = send(client, POLL, 0);
            if (state.phase == phase) return state;
            Thread.sleep(35);
        } while (System.nanoTime() < end);
        throw new AssertionError("Approval did not reach phase " + phase);
    }
    private static void reject(byte[] file, int at) throws Exception {
        byte[] changed = file.clone();
        changed[at] = (byte)(changed[at] == '0' ? '1' : '0');
        ApprovalClient bad = new ApprovalClient(changed);
        try {
            send(bad, POLL, 0);
            throw new AssertionError("Invalid pairing accepted");
        } catch (IOException expected) {
            // TLS alert for a changed pin, EOF for an incorrect client key.
        } finally {
            bad.destroy();
        }
    }
    public static void main(String[] args) throws Exception {
        byte[] file = Files.readAllBytes(Paths.get(args[0]));
        ApprovalClient client = new ApprovalClient(file);
        for (String invalid : new String[]{"", "test\n", "\u0000", new String(new char[128]).replace('\0', 'ä')}) {
            try {
                request(AUTHENTICATE, 1, invalid);
                throw new AssertionError("Invalid password accepted");
            } catch (IllegalArgumentException expected) {}
        }
        State first = waitFor(client, REVIEW);
        check(first.accepted && first.id > 0 && first.machine.contains("@"));
        check(first.command.equals("[\"/usr/bin/example\", \"check\", \"one argument; $HOME\"]"));
        check(first.reason.equals("Check the print service"));
        reject(file, file.length - 130);
        reject(file, file.length - 65);
        check(!send(client, AUTHENTICATE, first.id).accepted);
        check(!send(client, APPROVE, first.id + 1).accepted);
        check(send(client, APPROVE, first.id).accepted);
        check(!send(client, APPROVE, first.id).accepted);
        State login = waitFor(client, PASSWORD);
        check(login.owner == PHONE && login.id != first.id);
        check(!send(client, AUTHENTICATE, first.id).accepted);
        check(send(client, AUTHENTICATE, login.id).accepted);
        check(!send(client, AUTHENTICATE, login.id).accepted);
        State second = waitFor(client, REVIEW);
        check(second.id != first.id && second.command.equals(first.command));
        check(!send(client, APPROVE, first.id).accepted);
        check(send(client, DENY, second.id).accepted);
        waitFor(client, IDLE);
        client.destroy();
        System.out.println("PASS paired Android client, pin and key checks, one-use challenges and fresh review for identical commands");
    }
}
