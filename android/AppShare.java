package org.flexscript.collie;

import android.accessibilityservice.AccessibilityService;
import android.app.KeyguardManager;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.drawable.GradientDrawable;
import android.hardware.HardwareBuffer;
import android.net.LocalServerSocket;
import android.net.LocalSocket;
import android.os.Bundle;
import android.os.Handler;
import android.os.PowerManager;
import android.os.SystemClock;
import android.system.Os;
import android.system.OsConstants;
import android.view.Display;
import android.view.Gravity;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;
import android.widget.Button;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;

/** One confirmed Android session. A local chat never opens a listening socket.
 * The scope is fixed at startup, never by an incoming command. */
final class AppShare {
    private static final String SOCKET="org.flexscript.collie.share.v1";
    private static final String DEVICE_SOCKET="org.flexscript.collie.device.v1";
    static final int WIDTH=540, HEIGHT=960;
    private static final int SHELL_UID=2000;
    private static final long WAIT_MS=120000, LIMIT_MS=900000;
    private final CollieAccessibilityService service;
    private final String app;
    private final DeviceControls device;
    private final Handler main=HardwareAccessibility.MAIN;
    private final WindowManager manager;
    private final Button stop;
    private LocalServerSocket server;
    private volatile LocalSocket peer;
    private volatile boolean closed;
    private volatile long lastRequest;
    private boolean foreground;
    private boolean local;
    private ByteBuffer reference, sample;
    private static native int nativeTouchStale(ByteBuffer before,ByteBuffer after,int x1,int y1,int x2,int y2);
    private long started, missingSince;
    // Android can report no active root for a few frames between activities.
    // This state never grants permission to capture a frame or deliver input.
    private static final class BetweenWindows extends IOException {}
    // Only fixed reasons are safe to log. Android exceptions can include
    // application names, UI text or information about the connected peer.
    private static final class ShareEnded extends IOException {
        ShareEnded(String reason) { super(reason); }
    }
    private final Rect frame=new Rect();
    private int windowId=-1, sourceWidth, sourceHeight;
    private String windowPackage;
    private boolean inspected;
    private long lastCaptureRequest;
    private static final long CAPTURE_INTERVAL_MS=440;
    private static final class CaptureThrottled extends IOException {}

    AppShare(CollieAccessibilityService service,boolean wholeDevice,String app,String title) {
        if (wholeDevice!=(app==null)) throw new IllegalArgumentException("Invalid sharing scope");
        this.service=service;
        this.app=app;
        device=wholeDevice?new DeviceControls(service):null;
        manager=service.getSystemService(WindowManager.class);
        stop=new Button(service);
        stop.setAllCaps(false);stop.setTextSize(13);stop.setTextColor(0xff14201c);
        stop.setPadding(dp(13),0,dp(13),0);stop.setMaxLines(1);
        stop.setText("Waiting  ·  Stop");
        stop.setContentDescription("Stop sharing "+title);
        stop.setOnClickListener(v->stop());
        GradientDrawable bg=new GradientDrawable();bg.setCornerRadius(dp(22));bg.setColor(0xffc7eaab);
        stop.setBackground(bg);
    }
    private int dp(int value) {return Math.round(value*service.getResources().getDisplayMetrics().density);}

    // start, watchdog, and stop run on the Android main thread.
    void start() throws Exception {
        server=new LocalServerSocket(device==null?SOCKET:DEVICE_SOCKET);
        showStop();
        new Thread(this::serve,"Collie shared window").start();
    }
    void startLocal() {
        if (device==null || server!=null) throw new IllegalStateException();
        local=true;
        showStop();
    }
    private void showStop() {
        WindowManager.LayoutParams p=new WindowManager.LayoutParams(-2,dp(48),
                WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
                PixelFormat.TRANSLUCENT);
        p.gravity=Gravity.TOP|Gravity.CENTER_HORIZONTAL;
        if (device!=null) {
            // Keep the address bar and other top-row controls usable.
            p.setFitInsetsTypes(0);
            p.flags|=WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN;
            p.layoutInDisplayCutoutMode=WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
            p.height=dp(38);p.y=dp(4);
            stop.setText(local?"Collie  ·  Stop":"Device waiting  ·  Stop");
        }
        try {
            manager.addView(stop,p);
        } catch (RuntimeException error) {closeServer();throw error;}
        started=lastRequest=SystemClock.elapsedRealtime();
        service.sharing=this;
        main.postDelayed(watchdog,350);
    }
    private final Runnable watchdog=new Runnable() {
        public void run() {
            if (closed) return;
            long now=SystemClock.elapsedRealtime();
            try {
                AccessibilityNodeInfo active=root();
                missingSince=0;
                if (active!=null) foreground=true;
                else if (foreground||now-started>6000) {stop();return;}
            } catch (BetweenWindows transition) {
                if (missingSince==0) missingSince=now;
                if (now-missingSince>=(device==null?450:1250)) {stop();return;}
            } catch (RuntimeException error) {stop();return;}
            if (now-started>(local||peer!=null?LIMIT_MS:WAIT_MS)||now-lastRequest>(local?WAIT_MS:peer!=null?8000:WAIT_MS)
                    ||!stop.isAttachedToWindow()) {stop();return;}
            main.postDelayed(this,missingSince==0?350:50);
        }
    };
    private synchronized void closeServer() {
        if (server==null) return;
        try {Os.shutdown(server.getFileDescriptor(),OsConstants.SHUT_RDWR);} catch (Exception ignored) {}
        try {server.close();} catch (IOException ignored) {}
        server=null;
    }
    void stop() {
        if (closed) return;
        closed=true;
        main.removeCallbacks(watchdog);
        if (service.sharing==this) service.sharing=null;
        if (stop.isAttachedToWindow()) manager.removeViewImmediate(stop);
        closeServer();
        LocalSocket s=peer;
        if (s!=null) {
            try {s.shutdownInput();} catch (IOException ignored) {}
            try {s.shutdownOutput();} catch (IOException ignored) {}
            try {s.close();} catch (IOException ignored) {}
        }
        HardwareAccessibility.leaveExclusive();
    }
    private AccessibilityNodeInfo root() throws BetweenWindows {
        if (closed || HardwareAccessibility.service!=service || HardwareAccessibility.paused(service)
                || !service.getSystemService(PowerManager.class).isInteractive()
                || service.getSystemService(KeyguardManager.class).isKeyguardLocked()) return null;
        AccessibilityNodeInfo node=service.getRootInActiveWindow();
        if (node==null) throw new BetweenWindows();
        String name=node.getPackageName()==null?"":node.getPackageName().toString();
        if (device==null && !app.equals(name)) return null;
        AccessibilityWindowInfo win=node.getWindow();
        if (win==null||!win.isActive()) throw new BetweenWindows();
        if (device!=null) return device.accepts(win,node,name)?node:null;
        return win.getType()==AccessibilityWindowInfo.TYPE_APPLICATION?node:null;
    }
    private void serve() {
        try {
            LocalServerSocket listener=server;
            while (!closed && listener!=null) {
                try (LocalSocket client=listener.accept()) {
                    if (client.getPeerCredentials().getUid()!=SHELL_UID) continue;
                    if (closed) break;
                    lastRequest=SystemClock.elapsedRealtime();
                    peer=client;
                    closeServer();
                    client.setSoTimeout(6000);
                    DataInputStream in=new DataInputStream(client.getInputStream());
                    DataOutputStream out=new DataOutputStream(client.getOutputStream());
                    byte[] packet=new byte[544];
                    boolean ready=false;
                    while (!closed) {
                        in.readFully(packet);
                        lastRequest=SystemClock.elapsedRealtime();
                        if (!ready) {
                            if (ByteBuffer.wrap(packet).order(ByteOrder.LITTLE_ENDIAN).getLong(8)!=6) return;
                            while (!closed && SystemClock.elapsedRealtime()-started<6000) {
                                try {if (root()!=null) break;} catch (BetweenWindows ignored) {}
                                Thread.sleep(40);
                            }
                            main.post(()->{if (!closed) stop.setText(device==null?"Collie  ·  Stop":"Device  ·  Stop");});
                            ready=true;
                        }
                        ByteBuffer b=ByteBuffer.wrap(packet).order(ByteOrder.LITTLE_ENDIAN);
                        long seq=b.getLong(0), op=b.getLong(8), x=b.getLong(16), y=b.getLong(24);
                        int end=32;while (end<packet.length && packet[end]!=0) end++;
                        String text=new String(packet,32,end-32,StandardCharsets.UTF_8);
                        if (op<2||op>8||x!=(int)x||y!=(int)y||closed) return;
                        if (device==null && (op>6 || (op==5&&x==2))) return;
                        byte[] jpg=null;
                        boolean ok;
                        if (op==6) {
                            jpg=screenshot();ok=true;
                            if (seq>0) inspected=true;
                        } else if (device!=null && seq>=0 && !inspected) {
                            // Passive previews must not authorize script input
                            // in a window the chat has never requested.
                            ok=false;
                        } else {
                            if (seq<0) inspected=false;
                            ok=input((int)op,(int)x,(int)y,text);
                        }
                        if (closed) return;
                        out.writeInt(0x43415031);out.writeInt(ok?1:0);out.writeInt(jpg==null?0:jpg.length);
                        if (jpg!=null) out.write(jpg);
                        out.flush();
                    }
                }
                break;
            }
        } catch (Exception error) {
            if (!closed && !(error instanceof java.io.EOFException)) {
                Throwable cause=error instanceof java.util.concurrent.ExecutionException ? error.getCause() : error;
                String reason=cause instanceof ShareEnded ? cause.getMessage() : error.getClass().getSimpleName();
                android.util.Log.w("Collie","Android sharing ended ("+reason+")");
            }
        } finally {main.post(this::stop);}
    }

    private AccessibilityNodeInfo checkedRoot() throws IOException {
        AccessibilityNodeInfo n=root();
        if (n==null) throw new ShareEnded("Unavailable window");
        return n;
    }

    // The single-app path only ever captures its selected window. Device mode
    // checks that Android permits window capture before reading the display.
    private byte[] screenshot() throws Exception {return screenshot(false);}
    private byte[] screenshot(boolean checkOnly) throws Exception {
        // A new activity within the chosen app can replace the window while
        // Android is capturing it. Retry only within the current budget. Losing
        // the selected package, a protected field or Stop still ends sharing.
        long deadline=SystemClock.elapsedRealtime()+(device==null?1250:2450);
        int attempts=0;
        while (attempts<(device==null?2:4) && SystemClock.elapsedRealtime()<deadline) {
            long wait=lastCaptureRequest+CAPTURE_INTERVAL_MS-SystemClock.elapsedRealtime();
            if (wait>0) Thread.sleep(wait);
            if (closed || SystemClock.elapsedRealtime()>=deadline) break;
            try {
                AccessibilityNodeInfo active=checkedRoot();
                attempts++;
                byte[] jpeg=capture(active,checkOnly);
                if (jpeg!=null) return jpeg;
            } catch (BetweenWindows transition) {
                Thread.sleep(40);
            }
        }
        throw new ShareEnded("Window did not settle");
    }
    private AccessibilityService.ScreenshotResult readScreen(int id,boolean display) throws Exception {
        CompletableFuture<AccessibilityService.ScreenshotResult> result=new CompletableFuture<>();
        AccessibilityService.TakeScreenshotCallback callback=new AccessibilityService.TakeScreenshotCallback() {
            public void onSuccess(AccessibilityService.ScreenshotResult shot) {
                if (!result.complete(shot)) shot.getHardwareBuffer().close();
            }
            public void onFailure(int code) {
                if (code==AccessibilityService.ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT)
                    result.completeExceptionally(new CaptureThrottled());
                else result.completeExceptionally(new ShareEnded("Capture failed "+code));
            }
        };
        // In device mode the window and display requests can be far apart.
        // Pace the next capture from the later request, including failures.
        lastCaptureRequest=SystemClock.elapsedRealtime();
        if (display) {
            if (device==null) throw new IOException("Device capture not approved");
            service.takeScreenshot(Display.DEFAULT_DISPLAY,service.getMainExecutor(),callback);
        } else service.takeScreenshotOfWindow(id,service.getMainExecutor(),callback);
        try {return result.get(2500,TimeUnit.MILLISECONDS);}
        catch (java.util.concurrent.ExecutionException error) {
            // Return to screenshot() for a bounded, fully revalidated read.
            // Never replay an input when a screenshot is throttled.
            if (error.getCause() instanceof CaptureThrottled) return null;
            if (checkedRoot().getWindowId()!=id) return null;
            throw error;
        }
        catch (Exception error) {
            if (!result.cancel(false) && !result.isCompletedExceptionally()) result.join().getHardwareBuffer().close();
            throw error;
        }
    }
    private byte[] capture(AccessibilityNodeInfo n,boolean checkOnly) throws Exception {
        int id=n.getWindowId();
        String name=String.valueOf(n.getPackageName());
        controls(n);
        AccessibilityService.ScreenshotResult shot=readScreen(id,false);
        if (shot==null) return null;
        if (device!=null) {
            shot.getHardwareBuffer().close();
            if (checkedRoot().getWindowId()!=id) return null;
            shot=readScreen(id,true);
            if (shot==null) return null;
        }
        try (HardwareBuffer buffer=shot.getHardwareBuffer()) {
            int w=buffer.getWidth(),h=buffer.getHeight();
            if (w<1||h<1||(long)w*h>16000000) throw new IOException("Invalid window size");
            Bitmap hw=Bitmap.wrapHardwareBuffer(buffer,shot.getColorSpace());
            if (hw==null) throw new IOException("No bitmap");
            Bitmap raw;
            try {raw=hw.copy(Bitmap.Config.ARGB_8888,false);} finally {hw.recycle();}
            if (raw==null) throw new IOException("No pixels");
            Bitmap scaled=Bitmap.createBitmap(WIDTH,HEIGHT,Bitmap.Config.ARGB_8888);
            try {
                float scale=Math.min((float)WIDTH/w,(float)HEIGHT/h);
                int dw=Math.round(w*scale),dh=Math.round(h*scale);
                frame.set(0,0,dw,dh);frame.offset((WIDTH-dw)/2,(HEIGHT-dh)/2);
                Canvas canvas=new Canvas(scaled);canvas.drawColor(Color.BLACK);
                canvas.drawBitmap(raw,null,frame,new Paint(Paint.FILTER_BITMAP_FLAG));
                ByteArrayOutputStream jpeg=new ByteArrayOutputStream();
                if (!checkOnly && (!scaled.compress(Bitmap.CompressFormat.JPEG,86,jpeg)||jpeg.size()>524288)) throw new IOException("No frame");
                AccessibilityNodeInfo active=checkedRoot();
                if (active.getWindowId()!=id || !name.equals(String.valueOf(active.getPackageName()))) return null;
                controls(active);
                if (!matches(active) || w!=sourceWidth || h!=sourceHeight) inspected=false;
                windowId=id;windowPackage=name;sourceWidth=w;sourceHeight=h;
                if (local) {
                    if (scaled.getRowBytes()!=WIDTH*4) throw new ShareEnded("Unsupported pixel format");
                    if (sample==null) sample=ByteBuffer.allocateDirect(WIDTH*HEIGHT*4);
                    sample.clear();
                    scaled.copyPixelsToBuffer(sample);
                }
                return jpeg.toByteArray();
            } finally {raw.recycle();scaled.recycle();}
        }
    }

    // The local path has only two input primitives. Window and private-field
    // checks can veto them, but never provide a target or reposition a touch.
    boolean stopped() {return closed;}
    byte[] localView(boolean first) throws Exception {
        if (!local || closed) throw new ShareEnded("Phone control stopped");
        inspected=false;
        lastRequest=SystemClock.elapsedRealtime();
        if (first) {
            // Give the launcher time to replace the confirmation screen.
            while (!closed && SystemClock.elapsedRealtime()-started<3500) {
                try {if (root()!=null) break;} catch (BetweenWindows ignored) {}
                Thread.sleep(40);
            }
        }
        byte[] image=screenshot();
        if (closed) throw new ShareEnded("Phone control stopped");
        ByteBuffer previous=reference;reference=sample;sample=previous;
        inspected=true;
        return image;
    }
    boolean localTouch(int x1,int y1,int x2,int y2,PlatformTask.Check owner) throws Exception {
        if (!local || closed || !inspected || reference==null) return false;
        VmHardware.check();
        screenshot(true);
        boolean valid=inspected;
        inspected=false; // even a rejected action needs a new model observation
        if (!valid || closed || !frame.contains(x1,y1) || !frame.contains(x2,y2)
                || nativeTouchStale(reference,sample,x1,y1,x2,y2)!=0) return false;
        VmHardware.check();
        lastRequest=SystemClock.elapsedRealtime();
        if (x1==x2 && y1==y2) return input(2,x1,y1,"",owner);
        return input(8,(x1<<10)|y1,(x2<<10)|y2,"",owner);
    }

    private ArrayList<AccessibilityNodeInfo> controls(AccessibilityNodeInfo first) throws IOException {
        // Chrome reports offscreen content for long pages. Walk even invisible
        // containers to check their visible descendants, retaining only visible
        // controls. Bound both the traversal and the number of input targets.
        ArrayList<AccessibilityNodeInfo> nodes=new ArrayList<>();
        ArrayDeque<AccessibilityNodeInfo> pending=new ArrayDeque<>();
        pending.add(first);
        int budget=device==null?512:16384;
        while (!pending.isEmpty()) {
            if (closed) throw new ShareEnded("Stopped");
            AccessibilityNodeInfo n=pending.removeFirst();
            if (n.isVisibleToUser()) {
                if (HardwareAccessibility.sensitive(n)||(device!=null&&device.privateControl(n)))
                    throw new ShareEnded("Private field");
                if (nodes.size()>=2048) throw new ShareEnded("Too many visible controls");
                nodes.add(n);
            }
            int count=n.getChildCount();
            if (--budget<count+pending.size()) throw new ShareEnded("Too many controls");
            for (int k=0;k<count;k++) {
                AccessibilityNodeInfo child=n.getChild(k);
                if (child!=null) pending.addLast(child);
            }
        }
        return nodes;
    }
    private boolean allowed(AccessibilityNodeInfo node) {
        return !closed && node!=null && node.isVisibleToUser() && node.isEnabled()
                && node.getWindowId()==windowId && windowPackage.equals(String.valueOf(node.getPackageName()))
                && !HardwareAccessibility.sensitive(node) && (device==null||!device.privateControl(node));
    }
    private boolean input(int op,int x,int y,String text) throws Exception {
        return input(op,x,y,text,null);
    }
    private boolean input(int op,int x,int y,String text,PlatformTask.Check owner) throws Exception {
        // Scan on the worker so the phone's Stop button remains responsive.
        // Serialize the last window check and dispatch with Stop on main.
        ArrayList<AccessibilityNodeInfo> nodes;
        try {
            AccessibilityNodeInfo first=checkedRoot();
            if (!matches(first)) return false;
            nodes=controls(first);
        } catch (BetweenWindows transition) {return false;}
        CompletableFuture<Boolean> result=new CompletableFuture<>();
        main.post(()->{
            try {
                if (owner!=null) owner.run();
                if (closed || SystemClock.elapsedRealtime()-lastRequest>=2500 || !matches(checkedRoot())) {
                    result.complete(false);
                } else if (device!=null && (op==2 || op==3 || op==8)) {
                    if (!gesture(op,x,y,result)) result.complete(false);
                } else result.complete(perform(op,x,y,text,nodes));
            } catch (BetweenWindows transition) {result.complete(false);}
            catch (Exception e) {result.completeExceptionally(e);}
        });
        return result.get(2500,TimeUnit.MILLISECONDS);
    }
    private boolean matches(AccessibilityNodeInfo root) {
        return root.getWindowId()==windowId && windowPackage!=null
                && windowPackage.equals(String.valueOf(root.getPackageName()));
    }
    private boolean gesture(int op,int x,int y,CompletableFuture<Boolean> result) {
        if (op==3) {
            if (x!=1&&x!=-1) return false;
            int mid=sourceHeight/2, by=sourceHeight/5*x;
            return device.gesture(sourceWidth/2,mid+by,sourceWidth/2,mid-by,result);
        }
        // Swipes carry two packed coordinate pairs in the same 540 x 960
        // image space as taps. Reject either endpoint in a letterbox margin.
        int x1=op==8?x>>10:x, y1=op==8?x&1023:y;
        int x2=op==8?y>>10:x, y2=op==8?y&1023:y;
        if (!frame.contains(x1,y1)||!frame.contains(x2,y2)) return false;
        return device.gesture((x1-frame.left)*sourceWidth/frame.width(),
                (y1-frame.top)*sourceHeight/frame.height(),
                (x2-frame.left)*sourceWidth/frame.width(),
                (y2-frame.top)*sourceHeight/frame.height(),result);
    }
    private boolean perform(int op,int x,int y,String text,ArrayList<AccessibilityNodeInfo> nodes) throws Exception {
        if (device!=null && op==7 && x!=6) {
            if (y!=0) return false;
            boolean accepted=x==7?device.launch(text):text.isEmpty()&&device.navigate(x);
            if (accepted) windowId=-1;
            return accepted;
        }
        if (op==2) {
            if (!frame.contains(x,y)) return false;
            x=(x-frame.left)*sourceWidth/frame.width();y=(y-frame.top)*sourceHeight/frame.height();
        }
        AccessibilityNodeInfo target=null;
        Rect bounds=new Rect();
        for (AccessibilityNodeInfo n:nodes) {
            if (!allowed(n)) continue;
            if (op==2) {
                n.getBoundsInWindow(bounds);
                if (n.isClickable()&&bounds.contains(x,y)) target=n;
            } else if (op==3 && (x==1||x==-1) && n.isScrollable()) {
                if (target!=null) return false;
                target=n;
            } else if (op==4 && !text.isEmpty() && ((n.getText()!=null&&text.equalsIgnoreCase(n.getText().toString()))
                    ||(n.getContentDescription()!=null&&text.equalsIgnoreCase(n.getContentDescription().toString())))) {
                AccessibilityNodeInfo hit=n;int depth=0;
                while (allowed(hit)&&!hit.isClickable()&&depth++<32) hit=hit.getParent();
                if (!allowed(hit)||!hit.isClickable()) continue;
                if (target!=null&&!target.equals(hit)) return false;
                target=hit;
            } else if ((op==5 || (op==7&&x==6)) && n.isFocused()&&n.isEditable()) target=n;
        }
        if (target==null||!target.refresh()||!allowed(target)) return false;
        if (checkedRoot().getWindowId()!=windowId) return false;
        if (op==2) {
            target.getBoundsInWindow(bounds);
            if (!bounds.contains(x,y)||!target.isClickable()) return false;
        }
        if (op==7 && device!=null && x==6 && target.isFocused() && target.isEditable()) {
            return target.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.getId());
        }
        if (op==5) {
            if (!target.isFocused()||!target.isEditable()) return false;
            CharSequence old=target.getText();String value=old==null||target.isShowingHintText()?"":old.toString();
            if (device!=null && x==2 && !text.isEmpty()) {value="";x=0;}
            if (value.length()+text.length()>4096) return false;
            if (x==1&&text.isEmpty()) {
                if (value.isEmpty()) return false;
                value=value.substring(0,value.offsetByCodePoints(value.length(),-1));
            } else if (x==0&&!text.isEmpty()) value+=text;
            else return false;
            Bundle args=new Bundle();args.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,value);
            return target.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT,args);
        }
        if (op==3) return target.performAction(x>0?AccessibilityNodeInfo.ACTION_SCROLL_FORWARD:AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD);
        return target.isClickable()&&target.performAction(AccessibilityNodeInfo.ACTION_CLICK);
    }
}
