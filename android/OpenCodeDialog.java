package org.flexscript.collie;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.text.InputType;
import android.view.View;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;

/** Credentials never enter the editable Flexscript UI, a draft or a saved state. */
final class OpenCodeDialog {
    private OpenCodeDialog() {}

    static void show(MainActivity host, boolean saved, boolean remove) {
        if (remove && !saved) return;
        AlertDialog.Builder builder = new AlertDialog.Builder(host)
            .setTitle(remove ? "Remove OpenCode Go?" : "OpenCode Go · GLM-5.4")
            .setNegativeButton(android.R.string.cancel, null);
        EditText key = new EditText(host);
        if (remove) {
            builder.setMessage("This deletes the key from this phone and turns off OpenCode Go.")
                .setPositiveButton("Remove", (dialog, button) -> host.changeGoKey(null));
        } else {
            key.setHint("OpenCode Go API key");
            key.setSingleLine(true);
            key.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD
                | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
            key.setSaveEnabled(false);
            key.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
            key.setImeOptions(EditorInfo.IME_ACTION_DONE | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
            key.setFilterTouchesWhenObscured(true);
            FrameLayout box = new FrameLayout(host);
            int pad = Math.round(20 * host.getResources().getDisplayMetrics().density);
            box.setPadding(pad, pad / 2, pad, 0);
            box.addView(key);
            builder.setMessage("Paste a key from OpenCode Console. When ChatGPT reaches its limits or no ChatGPT account is saved, Collie sends your conversation, tool results and supported attachments to OpenCode Go.")
                .setView(box).setPositiveButton(saved ? "Replace key" : "Save key", null);
        }
        AlertDialog dialog = builder.create();
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.setOnDismissListener(ignored -> key.getText().clear());
        dialog.setOnShowListener(ignored -> {
            View save = dialog.getButton(DialogInterface.BUTTON_POSITIVE);
            save.setFilterTouchesWhenObscured(true);
            if (remove) return;
            save.setOnClickListener(v -> {
                String value = key.getText().toString().trim();
                if (!ModelAccounts.validKey(value)) {
                    key.setError("Paste the key only, with no spaces or line breaks.");
                    return;
                }
                dialog.dismiss();
                host.changeGoKey(value);
            });
            key.setOnEditorActionListener((view, action, event) ->
                action == EditorInfo.IME_ACTION_DONE && save.performClick());
            key.requestFocus();
        });
        dialog.show();
    }
}
