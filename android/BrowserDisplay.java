package org.flexscript.collie;

import android.app.Presentation;
import android.content.Context;
import android.graphics.*;
import android.hardware.display.*;
import android.media.Image;
import android.media.ImageReader;
import android.os.*;
import android.text.TextUtils;
import android.view.*;
import android.view.inputmethod.*;
import android.webkit.WebView;
import android.widget.*;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.function.BooleanSupplier;
import org.json.JSONArray;

/** Main-thread-only compositor. No projection, Accessibility, ADB or injected system input. */
final class BrowserDisplay implements AutoCloseable {
    static final int WIDTH=540, HEIGHT=960;
    private static final int BAR=78, DPI=240;
    private final Handler main = new Handler(Looper.getMainLooper());
    private BrowserPage page;
    private ImageReader reader;
    private VirtualDisplay display;
    private Presentation window;
    private FrameLayout body;
    private TextView bar;
    private Image latest;
    private ByteBuffer packed;
    private String edit;
    private boolean select;
    private long gesture;
    private long draws, paint, showAfter;
    private boolean painting;
    private int x, y;

    void open(Context context, BrowserPage tab, Runnable lost) throws IOException {
        reader = ImageReader.newInstance(WIDTH, HEIGHT, PixelFormat.RGBA_8888, 4);
        reader.setOnImageAvailableListener(source -> {
            if (source != reader) return;
            try {
                Image image = source.acquireLatestImage();
                if (image != null) {
                    if (latest != null) latest.close();
                    latest = image;
                    ++draws;
                }
            } catch (RuntimeException failed) { lost.run(); }
        }, main);
        display = context.getSystemService(DisplayManager.class).createVirtualDisplay(
            "Collie Browser", WIDTH, HEIGHT, DPI, reader.getSurface(),
            DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY | DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION);
        if (display == null) throw new IOException("Private browser display unavailable.");
        window = new Presentation(context, display.getDisplay(), android.R.style.Theme_Material_Light_NoActionBar_Fullscreen);
        window.setOnDismissListener(dialog -> { if (window != null) lost.run(); });
        Window w = window.getWindow();
        w.addFlags(WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM | WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED);
        w.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN | WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING);
        page = tab;
        // WebView caches the density of its original display. Keep the phone's
        // density for handoff, and fit a 360dp viewport into the worker's frame.
        float scale = context.getResources().getDisplayMetrics().densityDpi / (float)DPI;
        int width = Math.round(WIDTH * scale), height = Math.round((HEIGHT - BAR) * scale);
        Context base = window.getContext();
        LinearLayout root = new LinearLayout(base);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.WHITE);
        bar = new TextView(base);
        bar.setTextSize(15);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setSingleLine(true);
        bar.setEllipsize(TextUtils.TruncateAt.END);
        bar.setPadding(22,0,22,0);
        root.addView(bar, new LinearLayout.LayoutParams(-1, BAR));
        body = new FrameLayout(base);
        root.addView(body, new LinearLayout.LayoutParams(-1,0,1));
        window.setContentView(root);
        page.mount(base, body, false);
        page.web.setLayoutParams(new FrameLayout.LayoutParams(width, height, Gravity.TOP | Gravity.LEFT));
        page.web.setPivotX(0);
        page.web.setPivotY(0);
        page.web.setScaleX(WIDTH / (float)width);
        page.web.setScaleY((HEIGHT-BAR) / (float)height);
        update();
        window.show();
        window.getWindow().setLayout(WIDTH, HEIGHT);
    }

    void update() {
        String origin = page.origin();
        String hint = origin.isEmpty() ? "Search or enter an HTTPS address" : origin;
        bar.setText(edit != null ? (edit.isEmpty() ? "│" : edit + "│") :
            (page.status.isEmpty() ? hint : page.status + (origin.isEmpty() ? "" : " · " + origin)));
        bar.setTextColor(edit == null ? 0xffe6f0ee : 0xff102018);
        bar.setBackgroundColor(edit == null ? 0xff192622 : 0xffc7e9ae);
        showAfter=draws+1;
    }

    // Let the compositor present the effect of an input before the worker observes it.
    // A site may load indefinitely, so the caller caps this wait and then observes progress.
    private void afterInput() {
        painting=true;
        page.web.postVisualStateCallback(++paint,new WebView.VisualStateCallback() {
            @Override public void onComplete(long requestId) {
                if (paint!=requestId || window==null) return;
                painting=false;
                showAfter=draws+1;
                page.web.invalidate();
            }
        });
    }

    boolean settling() {
        return gesture!=0 || painting || draws<showAfter || "Loading".equals(page.status);
    }

    boolean editingAddress(JSONArray action) {
        String op=action.optString(0);
        if ("key".equals(op) && "ctrl+l".equals(action.optString(1))) return true;
        return edit!=null && ("type".equals(op) || "key".equals(op));
    }

    // Keep at most one acquired frame. Copy only on a worker step or while the preview is visible.
    Bitmap snapshot(Bitmap reuse) throws IOException {
        if (latest == null) return null;
        Image.Plane plane = latest.getPlanes()[0];
        if (plane.getPixelStride()!=4 || latest.getWidth()!=WIDTH || latest.getHeight()!=HEIGHT)
            throw new IOException("Unexpected browser frame format.");
        int stride = plane.getRowStride(), line = WIDTH * 4;
        ByteBuffer data = plane.getBuffer().duplicate();
        data.rewind();
        if (stride != line) {
            if (packed == null) packed = ByteBuffer.allocateDirect(line * HEIGHT);
            packed.clear();
            for (int i=0; i<HEIGHT; ++i) {
                data.limit(i*stride + line).position(i*stride);
                packed.put(data);
            }
            packed.flip();
            data = packed;
        }
        Bitmap b = reuse == null ? Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888) : reuse;
        b.copyPixelsFromBuffer(data);
        return b;
    }

    private static void point(int x,int y) throws IOException {
        if (x<0 || y<0 || x>=WIDTH || y>=HEIGHT) throw new IOException("Point outside browser.");
    }

    // Already validated by dg_decision. The only touch target is our own WebView.
    int send(JSONArray action, BooleanSupplier current) throws Exception {
        String op = action.getString(0);
        WebView web = page.web;
        if ("tap".equals(op) || "swipe".equals(op)) {
            boolean swipe = op.equals("swipe");
            int x1=action.getInt(1), y1=action.getInt(2);
            int x2=swipe?action.getInt(3):x1, y2=swipe?action.getInt(4):y1;
            point(x1,y1); point(x2,y2);
            if (!swipe && y1 < BAR) { address(); return 0; }
            if (y1 < BAR || y2 < BAR || body.getWidth()!=WIDTH || body.getHeight()!=HEIGHT-BAR)
                throw new IOException("Gesture outside the current page.");
            edit = null;
            update();
            web.requestFocus();
            final long down = gesture = SystemClock.uptimeMillis();
            touch(MotionEvent.ACTION_DOWN, x1, y1-BAR);
            int count = swipe ? 12 : 1, duration = swipe ? 300 : 60;
            for (int i=1; i<=count; ++i) {
                final int step=i;
                main.postDelayed(() -> {
                    if (gesture!=down) return;
                    if (!current.getAsBoolean()) { cancelGesture(); return; }
                    touch(step==count ? MotionEvent.ACTION_UP : MotionEvent.ACTION_MOVE,
                        x1 + (x2-x1)*step/count, y1-BAR + (y2-y1)*step/count);
                    if (step==count) {
                        gesture = 0;
                        afterInput();
                    }
                }, duration*i/count);
            }
            return duration;
        }
        String text = action.getString(1);
        boolean key = "key".equals(op);
        if (key && text.equals("ctrl+l")) { address(); return 0; }
        if (key && text.equals("alt+left")) {
            edit = null;
            if (web.canGoBack()) web.goBack();
            update();
            return 0;
        }
        if (!key && (!"type".equals(op) || text.length() > 256 || text.matches("(?s).*\\p{Cntrl}.*")))
            throw new IOException("Invalid browser text.");
        if (edit != null) {
            if (!key) {
                edit = (select ? "" : edit) + text;
                select = false;
                if (edit.length()>2048) throw new IOException("Address too long.");
            } else if (text.equals("enter")) {
                String url = edit;
                edit = null;
                page.navigate(url);
            } else if (text.equals("ctrl+a")) select = true;
            else if (text.equals("backspace")) {
                edit = select || edit.isEmpty() ? "" : edit.substring(0, edit.offsetByCodePoints(edit.length(), -1));
                select = false;
            } else throw new IOException("Unsupported address key.");
            update();
            return 0;
        }
        EditorInfo info = new EditorInfo();
        InputConnection input = web.onCreateInputConnection(info);
        if (input == null || info.inputType == 0)
            throw new IOException("Tap a text field or select the address first.");
        int variant = info.inputType & android.text.InputType.TYPE_MASK_VARIATION;
        if (variant == android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD ||
            variant == android.text.InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
            variant == android.text.InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
            (info.inputType & 0xff) == (android.text.InputType.TYPE_CLASS_NUMBER | android.text.InputType.TYPE_NUMBER_VARIATION_PASSWORD))
            throw new IOException("Take over to enter private information.");
        boolean accepted;
        if (!key) accepted = input.commitText(text,1);
        else if (text.equals("ctrl+a")) accepted = input.performContextMenuAction(android.R.id.selectAll);
        else if (text.equals("backspace") || text.equals("enter")) {
            int code = text.equals("enter") ? KeyEvent.KEYCODE_ENTER : KeyEvent.KEYCODE_DEL;
            accepted = input.sendKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN,code));
            input.sendKeyEvent(new KeyEvent(KeyEvent.ACTION_UP,code));
        } else throw new IOException("Unsupported page key.");
        if (!accepted) throw new IOException("This field did not accept browser input.");
        afterInput();
        return 0;
    }

    private void address() {
        // Never put a previously visited URL's query or fragment into the agent's editor.
        edit="";
        select=true;
        update();
    }

    private void touch(int action,int atX,int atY) {
        MotionEvent event = MotionEvent.obtain(gesture,SystemClock.uptimeMillis(),action,x=atX,y=atY,0);
        event.setSource(InputDevice.SOURCE_TOUCHSCREEN);
        // Let the parent apply the inverse view transform to the entire gesture.
        try { body.dispatchTouchEvent(event); }
        finally { event.recycle(); }
    }

    void cancelGesture() {
        if (gesture!=0) {
            touch(MotionEvent.ACTION_CANCEL,x,y);
            gesture = 0;
        }
    }

    @Override public void close() {
        cancelGesture();
        main.removeCallbacksAndMessages(null);
        if (page!=null) {
            page.detach();
            page.web.setScaleX(1);
            page.web.setScaleY(1);
        }
        Presentation p = window;
        window = null;
        if (p!=null) { p.setOnDismissListener(null); p.dismiss(); }
        if (latest!=null) { latest.close(); latest = null; }
        if (display!=null) { display.release(); display = null; }
        if (reader!=null) { reader.close(); reader = null; }
        packed=null;
    }
}
