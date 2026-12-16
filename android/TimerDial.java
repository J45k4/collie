package org.flexscript.collie;

import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.drawable.Drawable;

/** The image source holds elapsed thousandths, just like the inline progress bar. */
final class TimerDial extends Drawable {
    static final String PREFIX = "resource:collie/ring/";
    private final Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float sweep;
    private int alpha = 255;

    TimerDial(String source) {
        int value = 0;
        try { value = Integer.parseInt(source.substring(PREFIX.length())); }
        catch (NumberFormatException ignored) {}
        sweep = Math.max(0, Math.min(1000, value)) * 0.36f;
        stroke.setStyle(Paint.Style.STROKE);
        stroke.setStrokeCap(Paint.Cap.ROUND);
    }

    @Override public void draw(Canvas canvas) {
        Rect b = getBounds();
        float size = Math.min(b.width(), b.height());
        float r = size * 86 / 182, x = b.exactCenterX(), y = b.exactCenterY();
        stroke.setStrokeWidth(size * 8 / 182);
        stroke.setColor(0xff35424a);
        stroke.setAlpha(alpha);
        canvas.drawCircle(x, y, r, stroke);
        if (sweep > 0) {
            stroke.setColor(0xffc5e3ae);
            stroke.setAlpha(alpha);
            canvas.drawArc(x - r, y - r, x + r, y + r, -90, sweep, false, stroke);
        }
    }

    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
    @Override public void setAlpha(int value) { alpha = value; invalidateSelf(); }
    @Override public void setColorFilter(ColorFilter filter) { stroke.setColorFilter(filter); invalidateSelf(); }
}
