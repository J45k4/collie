package org.flexscript.collie;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.text.InputFilter;
import android.text.InputType;
import android.view.View;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import java.io.IOException;

/** The one-time code is never a chat message or a managed UI field. */
final class DesktopAccountDialog {
    private DesktopAccountDialog() {}

    static void show(MainActivity host, String saved, boolean forget) {
        AlertDialog.Builder builder = new AlertDialog.Builder(host)
            .setNegativeButton(android.R.string.cancel, null);
        EditText address = new EditText(host), code = new EditText(host);
        if (forget) {
            builder.setTitle("Disconnect desktop?")
                .setMessage("Remove this link and revoke it on your computer if reachable. Phone logins and chats stay here.")
                .setPositiveButton("Disconnect", (d, which) -> host.changeDesktop("desktop_forget", null, null));
        } else {
            // setSingleLine installs its own text transformation. Set it before
            // the field types so the numeric password remains masked.
            address.setSingleLine(true);
            code.setSingleLine(true);
            address.setHint("https://your-desktop");
            address.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI
                | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
            address.setText(saved);
            address.setImeOptions(EditorInfo.IME_ACTION_NEXT | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
            address.setContentDescription("Desktop HTTPS address");
            code.setHint("10-digit pairing code");
            code.setContentDescription("Android pairing code");
            code.setInputType(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD);
            code.setTransformationMethod(android.text.method.PasswordTransformationMethod.getInstance());
            code.setFilters(new InputFilter[] { new InputFilter.LengthFilter(10) });
            code.setImeOptions(EditorInfo.IME_ACTION_DONE | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
            LinearLayout fields = new LinearLayout(host);
            fields.setOrientation(LinearLayout.VERTICAL);
            int pad = Math.round(20 * host.getResources().getDisplayMetrics().density);
            fields.setPadding(pad, pad / 2, pad, 0);
            for (EditText field : new EditText[] { address, code }) {
                field.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
                field.setSaveEnabled(false);
                field.setFilterTouchesWhenObscured(true);
                fields.addView(field);
            }
            ScrollView scroll = new ScrollView(host);
            scroll.addView(fields);
            builder.setTitle("Link desktop")
                .setMessage("On your computer, open Settings → Account → Link Android. Only link a trusted computer. It receives prompts, tool results and attachments and sends them to ChatGPT or OpenCode Go. GPT-Live calls use ChatGPT and send audio directly to OpenAI.")
                .setView(scroll).setPositiveButton("Link", null);
        }
        AlertDialog dialog = builder.create();
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.setOnDismissListener(ignored -> { code.getText().clear(); address.getText().clear(); });
        dialog.setOnShowListener(ignored -> {
            View save = dialog.getButton(DialogInterface.BUTTON_POSITIVE);
            save.setFilterTouchesWhenObscured(true);
            if (forget) return;
            save.setOnClickListener(v -> {
                String url;
                try { url = DesktopAccounts.origin(address.getText().toString()); }
                catch (IOException e) { address.setError(e.getMessage()); return; }
                String digits = code.getText().toString();
                if (!digits.matches("[0-9]{10}")) { code.setError("Enter the 10-digit code."); return; }
                dialog.dismiss();
                host.changeDesktop("desktop_pair", url, digits);
            });
            code.setOnEditorActionListener((view, action, event) ->
                action == EditorInfo.IME_ACTION_DONE && save.performClick());
            (saved.isEmpty() ? address : code).requestFocus();
        });
        dialog.show();
    }
}
