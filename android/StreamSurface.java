package org.flexscript.collie;

import android.content.Context;
import android.graphics.Matrix;
import android.graphics.SurfaceTexture;
import android.view.TextureView;
import org.webrtc.EglBase;
import org.webrtc.EglRenderer;
import org.webrtc.GlRectDrawer;
import org.webrtc.VideoFrame;
import org.webrtc.VideoSink;

/** An inline video texture. Frames never become bitmaps or UI wire data. */
final class StreamSurface extends TextureView implements TextureView.SurfaceTextureListener, VideoSink {
    private volatile EglRenderer renderer;
    private boolean started;
    private volatile int sourceWidth, sourceHeight;

    StreamSurface(Context context) {
        super(context);
        setOpaque(false);
        setSurfaceTextureListener(this);
    }

    // The WebRTC JNI library is initialized by the media worker before start.
    void start() {
        started = true;
        if (isAvailable()) onSurfaceTextureAvailable(getSurfaceTexture(), getWidth(), getHeight());
    }

    @Override public void onSurfaceTextureAvailable(SurfaceTexture texture, int w, int h) {
        if (!started || renderer != null) return;
        EglRenderer next = new EglRenderer("Collie stream");
        next.init((EglBase.Context) null, EglBase.CONFIG_PLAIN, new GlRectDrawer());
        next.createEglSurface(texture);
        renderer = next;
        // A reparented surface can have a different size while the source
        // resolution stays the same, so the next frame may not request a fit.
        fit();
    }

    @Override public void onFrame(VideoFrame frame) {
        EglRenderer active = renderer;
        if (active == null) return;
        int w = frame.getRotatedWidth(), h = frame.getRotatedHeight();
        if (w != sourceWidth || h != sourceHeight) {
            sourceWidth = w;
            sourceHeight = h;
            post(this::fit);
        }
        active.onFrame(frame);
    }

    private void fit() {
        int w = getWidth(), h = getHeight();
        if (w == 0 || h == 0 || sourceWidth <= 0 || sourceHeight <= 0) return;
        float ratio = (float)sourceWidth * h / (sourceHeight * (float)w);
        Matrix matrix = new Matrix();
        matrix.setScale(Math.min(1f,ratio), Math.min(1f,1f/ratio), w/2f, h/2f);
        setTransform(matrix);
    }

    void clear() {
        EglRenderer active = renderer;
        if (active != null) active.clearImage();
    }

    @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture surface) {
        EglRenderer active = renderer;
        renderer = null;
        if (active != null) active.release();
        return true;
    }

    @Override public void onSurfaceTextureUpdated(SurfaceTexture surface) {}
    @Override public void onSurfaceTextureSizeChanged(SurfaceTexture surface, int width, int height) { fit(); }
}
