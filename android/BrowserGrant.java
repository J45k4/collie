package org.flexscript.collie;

import android.app.KeyguardManager;
import android.graphics.Bitmap;
import android.os.*;
import android.util.Base64;
import java.io.*;
import java.util.UUID;
import java.util.concurrent.*;
import org.json.*;

/** One owner turn, one browser display and at most one visual worker at a time. */
final class BrowserGrant {
    final LocalBrowser host;
    final PlatformTask owner;
    final String token = UUID.randomUUID().toString();
    final String displayId = UUID.randomUUID().toString();
    // Display metadata only. The tab ID cannot authorize a worker or control
    // the service. Reuse the already-approved final frame, never a human view.
    volatile JSONObject result;
    private final long deadline = SystemClock.elapsedRealtime() + 300000;
    private final PowerManager power;
    private final KeyguardManager keyguard;
    volatile boolean ready, paused, ended;
    private volatile int revision;
    private volatile PlatformTask holder;
    private Bitmap frame;
    private byte[] jpeg;
    private boolean presented;
    private int seen;

    BrowserGrant(LocalBrowser host,PlatformTask owner) {
        this.host=host;
        this.owner=owner;
        power=owner.host.getSystemService(PowerManager.class);
        keyguard=owner.host.getSystemService(KeyguardManager.class);
    }

    boolean active() {
        return ready && !ended && !owner.cancelled && !owner.closed && host.grant==this && (owner.id==0 || owner.voiceBrowser()) &&
            owner.host.ownsPermissionRequest(owner.root) && SystemClock.elapsedRealtime()<deadline;
    }

    boolean unlocked() { return power.isInteractive() && !keyguard.isDeviceLocked() && !keyguard.isKeyguardLocked(); }

    // Main looper. A pre-pause decision can never cause a post-resume gesture.
    void pause(boolean value) {
        if (!active() || value==paused || (!value && !unlocked())) return;
        ++revision;
        paused=value;
        host.pauseChanged(this);
    }

    void revoke() {
        ended=true;
        PlatformTask job=holder;
        if (job!=null) job.cancel();
    }

    void cancelDelegate(String turn,long id) {
        PlatformTask job=holder;
        if (job!=null && owner.turn.equals(turn) && job.id==id) job.cancel();
    }

    private void check(PlatformTask job) throws Exception {
        job.check();
        owner.checkTurn();
        if (!active() || holder!=job) throw new IOException("Browser access ended. Leave control with the user.");
    }

    private void await(PlatformTask job) throws Exception {
        check(job);
        if (!unlocked()) owner.host.runOnUiThread(() -> pause(true));
        while (paused || !unlocked()) { Thread.sleep(90); check(job); }
    }

    // Called at the last possible moment before starting a network write, including a reused socket.
    void checkUpload(PlatformTask job) throws Exception {
        check(job);
        if (paused || !unlocked() || jpeg==null || revision!=seen || !CollieBrowserService.enabled(owner.host))
            throw new IOException("Browser screenshot sharing was paused.");
    }

    private boolean current(PlatformTask job,int generation) {
        return active() && holder==job && !job.cancelled && !job.closed && !paused && generation==revision && unlocked();
    }

    private <T> T onDisplay(PlatformTask job, Callable<T> fn) throws Exception {
        FutureTask<T> call = new FutureTask<>(() -> {
            check(job);
            if (!CollieBrowserService.enabled(owner.host)) throw new IOException("Browser notifications disabled.");
            return fn.call();
        });
        owner.host.runOnUiThread(call);
        try { return call.get(5,TimeUnit.SECONDS); }
        catch (ExecutionException e) {
            if (e.getCause() instanceof Exception) throw (Exception)e.getCause();
            throw e;
        } finally { call.cancel(false); }
    }

    // Ignore cursor blink and compression noise. Reject a changed touch target or a different page.
    private boolean changed(Bitmap now,JSONArray a) throws JSONException {
        if (now==null || frame==null) return true;
        String op=a.getString(0);
        boolean touch=op.equals("tap") || op.equals("swipe");
        int cx=touch?a.getInt(1):0, cy=touch?a.getInt(2):0;
        int total=0, nearby=0, area=0, diff=0;
        int width=BrowserDisplay.WIDTH;
        int[] oldRow=new int[width], newRow=new int[width];
        for(int y=2;y<BrowserDisplay.HEIGHT;y+=6) {
            frame.getPixels(oldRow,0,width,0,y,width,1);
            now.getPixels(newRow,0,width,0,y,width,1);
            for(int x=2;x<width;x+=6) {
                boolean near=touch && Math.abs(x-cx)<42 && Math.abs(y-cy)<36;
                ++total;
                if (near) ++area;
                int p=oldRow[x], q=newRow[x];
                if (Math.abs((p&255)-(q&255))+Math.abs((p>>8&255)-(q>>8&255))+Math.abs((p>>16&255)-(q>>16&255))>90) {
                    ++diff;
                    if (near) ++nearby;
                }
            }
        }
        return diff*6>total || nearby*10>area;
    }

    boolean input(PlatformTask job,JSONObject packet) throws Exception {
        JSONArray action=packet.getJSONArray("browser_action");
        boolean wait=action.getString(0).equals("wait");
        synchronized (this) {
            if (holder==null && wait) {
                holder=job;
                // A new worker may change the tab before it saves a frame.
                result=null;
            }
            if (holder!=job || (!wait && !presented)) throw new IOException("No matching browser screenshot.");
        }
        await(job);
        presented=false;
        int duration=0;
        if (!wait) {
            final int version=seen;
            duration=onDisplay(job,() -> {
                if (!current(job,version)) return -1;
                // A video playing below the trusted address bar must not prevent a new address.
                if (!host.display.editingAddress(action) && changed(host.display.snapshot(null),action)) return -1;
                return host.display.send(action,() -> current(job,version));
            });
        }
        boolean stale=duration<0;
        int settle=Math.min(2000,Math.max(180,packet.getInt("wait_ms")));
        Thread.sleep(Math.max(0,duration)+settle);
        final long until=SystemClock.elapsedRealtime()+2400;
        for (int i=0;i<60;++i) {
            await(job);
            final int version=revision;
            Bitmap next=onDisplay(job,() -> {
                if (!current(job,version)) return null;
                if (!wait && host.display.settling() && SystemClock.elapsedRealtime()<until) return null;
                return host.display.snapshot(null);
            });
            if (next==null) { Thread.sleep(75); continue; }
            ByteArrayOutputStream bytes=new ByteArrayOutputStream(65536);
            if (!next.compress(Bitmap.CompressFormat.JPEG,82,bytes)) throw new IOException("Cannot encode browser screen.");
            if (!current(job,version)) continue;
            stale |= !wait && version!=seen;
            seen=version;
            frame=next;
            jpeg=bytes.toByteArray();
            return stale;
        }
        throw new IOException("No frame arrived from the private browser display.");
    }

    void attach(PlatformTask job,JSONObject body) throws Exception {
        await(job);
        if (jpeg==null) throw new IOException("Missing browser screenshot.");
        if (seen!=revision) input(job,new JSONObject().put("browser_action",new JSONArray().put("wait").put(0)).put("wait_ms",0));
        JSONObject part=body.getJSONArray("input").getJSONObject(0).getJSONArray("content").getJSONObject(1);
        if (!"input_image".equals(part.getString("type"))) throw new IOException("Invalid browser image request.");
        part.put("image_url","data:image/jpeg;base64,"+Base64.encodeToString(jpeg,Base64.NO_WRAP));
        presented=true;
        checkUpload(job);
    }

    JSONObject evidence(PlatformTask job, String report) throws Exception {
        await(job);
        checkUpload(job);
        JSONObject saved=VmViews.saveJpeg(owner.root,jpeg,BrowserDisplay.WIDTH,BrowserDisplay.HEIGHT);
        checkUpload(job);
        result=new JSONObject(saved.toString()).put("path","Collie’s browser").put("browser_slot",host.slot)
            .put("browser_id",UUID.randomUUID().toString()).put("title",report);
        return saved;
    }

    synchronized void release(PlatformTask job) {
        if (holder!=job) return;
        frame=null;
        jpeg=null;
        presented=false;
        holder=null;
    }
}
