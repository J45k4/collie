package org.flexscript.collie;

import static org.flexscript.collie.ApprovalClient.*;
import android.app.Activity;
import android.content.Intent;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.InputType;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** A private in-app screen, outside chat state, mini-apps and the VM UI bridge. */
public final class DesktopApprovals extends Activity {
    private static final int PICK = 1, FG = 0xffedf2ed, MUTED = 0xffb4c0c3, GREEN = 0xffc5e3ae;
    private static final int BG = 0xff10151a, PANEL = 0xff20292f;
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable refresh = () -> send(POLL);
    private ApprovalPairing pairing;
    private ApprovalClient client;
    private ApprovalClient.State current;
    private boolean reserved, resumed, loading, deciding, answered;
    private volatile long generation;
    private LinearLayout body;
    private ScrollView scroll;
    private EditText password;
    private TextView status;
    private String pageStatus;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        reserved = HardwareAccessibility.enterApprovals();
        if (!reserved) {
            Toast.makeText(this, "Close Collie accessibility automation before opening approvals.", Toast.LENGTH_LONG).show();
            finish();
            return;
        }
        scroll = new ScrollView(this);
        scroll.setBackgroundColor(BG);
        scroll.setFillViewport(true);
        scroll.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        if (Build.VERSION.SDK_INT >= 30) {
            scroll.setOnApplyWindowInsetsListener((v, insets) -> {
                android.graphics.Insets edges = insets.getInsets(WindowInsets.Type.systemBars()
                        | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(edges.left, edges.top, edges.right, edges.bottom);
                return WindowInsets.CONSUMED;
            });
        }
        body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        body.setPadding(dp(20), dp(12), dp(20), dp(24));
        body.setSaveFromParentEnabled(false);
        if (Build.VERSION.SDK_INT >= 29) body.setImportantForContentCapture(View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS);
        scroll.addView(body, -1, -2);
        setContentView(scroll);
        pairing = new ApprovalPairing(this);
        configure(null, false);
    }

    @Override public boolean dispatchTouchEvent(MotionEvent event) {
        int flags = MotionEvent.FLAG_WINDOW_IS_OBSCURED;
        if (Build.VERSION.SDK_INT >= 29) flags |= MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED;
        return (event.getFlags() & flags) != 0 || super.dispatchTouchEvent(event);
    }

    @Override public void onResume() {
        super.onResume();
        resumed = true;
        if (client != null && !loading) send(POLL);
    }

    @Override public void onPause() {
        resumed = false;
        generation++;
        main.removeCallbacks(refresh);
        if (client != null) client.disconnect();
        wipe();
        deciding = false;
        current = null;
        super.onPause();
    }

    @Override public void onDestroy() {
        if (reserved) HardwareAccessibility.leaveApprovals();
        if (client != null) client.destroy();
        io.shutdown();
        super.onDestroy();
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }
    private GradientDrawable background(int color) {
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(color);
        shape.setCornerRadius(dp(12));
        return shape;
    }
    private void add(View view) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.topMargin = dp(12);
        view.setSaveEnabled(false);
        body.addView(view, lp);
    }
    private TextView label(String value, int size, int color) {
        TextView t = new TextView(this);
        t.setText(value);
        t.setTextColor(color);
        t.setTextSize(size);
        t.setLineSpacing(dp(2), 1);
        add(t);
        return t;
    }
    private Button button(String text, boolean primary, Runnable click) {
        Button b = new Button(this);
        b.setAllCaps(false);
        b.setText(text);
        b.setTextSize(16);
        b.setMinHeight(dp(50));
        b.setFilterTouchesWhenObscured(true);
        b.setBackground(background(primary ? GREEN : PANEL));
        b.setTextColor(primary ? BG : FG);
        b.setOnClickListener(v -> click.run());
        add(b);
        return b;
    }
    private void wipe() {
        if (password != null) password.getText().clear();
    }
    private void page(String message) {
        wipe();
        password = null;
        body.removeAllViews();
        scroll.scrollTo(0, 0);
        Button close = button("‹  Back to Collie", false, this::finish);
        close.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
        close.setPadding(dp(12), 0, 0, 0);
        label("Desktop approvals", 23, FG).setTypeface(Typeface.DEFAULT_BOLD);
        pageStatus = message;
        status = label(pageStatus, 15, MUTED);
    }

    // Keep the verified machine visible even if a stale decision was refused
    // and the server has already sent a different proposal.
    private void notice(String message) { status.setText(pageStatus + "\n" + message); }

    private void pick() {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
        startActivityForResult(intent, PICK);
    }
    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request == PICK && result == RESULT_OK && data != null && data.getData() != null)
            configure(data.getData(), false);
    }

    private void configure(Uri importFile, boolean forget) {
        generation++;
        main.removeCallbacks(refresh);
        loading = true;
        if (client != null) client.destroy();
        client = null;
        current = null;
        page("Opening pairing…");
        io.execute(() -> {
            try {
                if (forget) pairing.forget();
                ApprovalClient loaded = importFile == null ? pairing.load()
                        : pairing.save(getContentResolver().openInputStream(importFile));
                main.post(() -> {
                    if (isDestroyed()) { if (loaded != null) loaded.destroy(); return; }
                    loading = false;
                    client = loaded;
                    if (client == null) {
                        page("Pair a desktop to review one command at a time over an SSH tunnel or Tailscale.");
                        label("Run collie-pair on the desktop. Import only the phone.collie file you transferred privately from that machine.", 16, FG);
                        button("Choose pairing file", true, this::pick);
                        label("Delete the transfer copies after pairing. Requests appear while Collie is open.", 14, MUTED);
                    } else {
                        page("Connecting to " + client.host + "…");
                        if (resumed) send(POLL);
                    }
                });
            } catch (Exception e) {
                main.post(() -> {
                    if (isDestroyed()) return;
                    loading = false;
                    page("Could not open the private pairing. Check your file or pair again.");
                    button("Choose pairing file", true, this::pick);
                    button("Forget desktop", false, () -> configure(null, true));
                });
            }
        });
    }

    private void send(int action) {
        if (!resumed || loading || deciding || client == null || (action != POLL && current == null)) return;
        byte[] frame;
        try {
            frame = request(action, action == POLL ? 0 : current.id, password == null ? null : password.getText());
        } catch (IllegalArgumentException invalid) {
            notice(invalid.getMessage());
            return;
        }
        if (action != POLL) {
            deciding = true;
            wipe();
            notice("Sending decision…");
        }
        main.removeCallbacks(refresh);
        long version = ++generation;
        ApprovalClient target = client;
        io.execute(() -> {
            try {
                if (generation != version) return;
                State state = target.exchange(frame);
                main.post(() -> {
                    if (generation != version || !resumed) return;
                    deciding = false;
                    if (action != POLL) answered = state.accepted;
                    if (current == null || state.id != current.id || action != POLL) show(state);
                    if (!state.accepted) notice("This request changed. Your decision was ignored.");
                    main.postDelayed(refresh, state.phase == IDLE ? 2000 : 900);
                });
            } catch (Exception e) {
                main.post(() -> {
                    if (generation != version || !resumed) return;
                    deciding = false;
                    current = null;
                    page(action == POLL ? "Cannot verify or reach " + target.host
                            + ". Check the tunnel, desktop and pairing." : "Connection lost. Check the desktop before trying again.");
                    button("Reconnect", true, refresh);
                    button("Forget desktop", false, () -> configure(null, true));
                });
            } finally {
                Arrays.fill(frame, (byte) 0);
            }
        });
    }

    private void decide(State state, int action) {
        if (state == current) send(action);
    }

    private void show(State state) {
        current = state;
        if (state.phase == IDLE) {
            page("Connected to " + state.machine + "  ·  " + client.host);
            label(answered ? "Request closed. Check the desktop chat for the result." : "No pending requests", 19, FG);
            label("You can return to chat. A banner appears when a command needs your approval.", 15, MUTED);
            button("Forget desktop", false, () -> configure(null, true));
            return;
        }
        if (state.phase == REVIEW) answered = false;
        page("Run as root  ·  " + state.machine);
        label("Requested by Collie  ·  " + state.reason, 16, FG);
        TextView command = label(state.command, 15, FG);
        command.setTypeface(Typeface.MONOSPACE);
        command.setBackground(background(PANEL));
        command.setPadding(dp(14), dp(12), dp(14), dp(12));
        label("One command, from /. Output will be shared with the model and saved in the desktop chat.", 14, MUTED);
        if (state.phase == REVIEW) {
            button("Approve once", true, () -> decide(state, APPROVE));
            button("Deny", false, () -> decide(state, DENY));
            return;
        }
        if (state.phase == PASSWORD && state.owner == PHONE) {
            label("Enter your Linux password for sudo", 16, FG);
            password = new EditText(this);
            password.setSingleLine(true);
            password.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD
                    | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
            password.setImeOptions(EditorInfo.IME_ACTION_DONE | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
                    | EditorInfo.IME_FLAG_NO_EXTRACT_UI);
            password.setHint("Password");
            password.setTextColor(FG);
            password.setLongClickable(false);
            password.setFilterTouchesWhenObscured(true);
            password.setOnEditorActionListener((v, action, key) -> {
                if (action != EditorInfo.IME_ACTION_DONE || v != password) return false;
                decide(state, AUTHENTICATE);
                return true;
            });
            add(password);
            button("Authenticate & run", true, () -> decide(state, AUTHENTICATE));
        } else {
            label(state.phase == PASSWORD ? "Waiting for a password on the desktop." : "Waiting for sudo…", 16, FG);
        }
        button("Cancel", false, () -> decide(state, DENY));
    }
}
