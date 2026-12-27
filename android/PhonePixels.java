package org.flexscript.collie;

import android.content.Intent;
import android.os.Build;
import android.os.Looper;
import android.util.Base64;
import java.io.IOException;
import org.json.JSONArray;
import org.json.JSONObject;

/** One chat turn on this device. No transport, UI element IDs or app commands. */
final class PhonePixels {
    private final PlatformTask task;
    private volatile AppShare session;
    private volatile boolean ended;
    private volatile boolean requested;
    private boolean first=true;
    private String latestImage;
    private boolean presented;
    private volatile PlatformTask holder;
    private byte[] pendingFrame;

    PhonePixels(PlatformTask task) {this.task=task;}
    boolean requested() {return requested;}
    boolean available() {
        return Build.VERSION.SDK_INT>=34 && !ended && (session==null || !session.stopped());
    }

    // A view ID in history alone is insufficient. Media can be omitted from
    // a request due to compaction, a missing preview or the media budget.
    // Only the main decision request can authorize the next coordinate input.
    synchronized void decision(JSONObject request) {
        if (holder!=null) return;
        presented=false;
        if (latestImage==null || ended) return;
        JSONArray input=request.optJSONArray("input");
        for (int i=input==null?-1:input.length()-1;i>=0;i--) {
            JSONObject item=input.optJSONObject(i);
            if (item==null || !"custom_tool_call_output".equals(item.optString("type"))) continue;
            JSONArray parts=item.optJSONArray("output");
            if (parts==null) continue;
            for (int j=0;j<parts.length();j++) {
                JSONObject part=parts.optJSONObject(j);
                if (part!=null && "input_image".equals(part.optString("type")) &&
                        latestImage.equals(part.optString("image_url"))) {
                    presented=true;
                    return;
                }
            }
        }
    }

    String endReason() {
        if (ended && requested && session==null) {
            if (HardwareAccessibility.service==null)
                return "Phone control didn’t start. Check “"+task.host.getString(R.string.accessibility_label)+
                    "” in Android Accessibility, then ask again and tap Start on Home.";
            return "Phone control didn’t start. This task wasn’t approved. To try again, send a new message and tap Start on Home.";
        }
        if (HardwareAccessibility.paused(task.host))
            return "You have control. Choose Allow again in Collie before requesting another task.";
        return "Phone control has ended. You have control.";
    }

    private void checkOwner() throws Exception {
        task.check();
        if (ended || task.id!=0 || task.host.phoneTurn(task.root)!=this ||
                (session!=null && session.stopped()) || HardwareAccessibility.paused(task.host))
            throw new VmHardware.Failure("user_control",endReason());
    }

    // Called only for the result of the private, user-confirmed Android screen.
    void start() throws Exception {
        checkOwner();
        CollieAccessibilityService service=HardwareAccessibility.service;
        if (session!=null || service==null || Build.VERSION.SDK_INT<34 || !HardwareAccessibility.enterExclusive())
            throw new IOException("Phone control unavailable. Check Accessibility and close other control sessions.");
        AppShare share=null;
        try {
            share=new AppShare(service,true,null,"this phone");
            share.startLocal();
            session=share;
            checkOwner();
            task.host.startActivity(new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        } catch (Exception failure) {
            ended=true;
            if (share==null) HardwareAccessibility.leaveExclusive();
            else share.stop();
            throw failure;
        }
    }

    void end() {
        ended=true;
        AppShare share=session;
        if (share==null) return;
        if (Looper.myLooper()==Looper.getMainLooper()) share.stop();
        else HardwareAccessibility.MAIN.post(share::stop);
    }

    private static PhonePixels owner(VmHardware.Context c) throws Exception {
        PhonePixels phone=c.host.phoneTurn(c.root);
        if (phone==null || Build.VERSION.SDK_INT<34)
            throw new VmHardware.Failure("unsupported","Use the main Android chat on Android 14 or newer.");
        return phone;
    }

    // Permission and Android consent run in the main chat before a job can
    // enter the queue. A worker cannot start a share or create another one.
    static int authorize(VmHardware.Context c) throws Exception {
        owner(c).requireShare();
        return 1;
    }
    private void requireShare() throws Exception {
        checkOwner();
        if (session!=null) return;
        if (!task.host.hardwareVisible) throw new VmHardware.Failure("foreground_required","Open Collie to approve phone control.");
        requested=true;
        throw new VmHardware.Consent(VmHardware.object("type","phone_pixels"));
    }
    static JSONObject call(VmHardware.Context c,String op,JSONArray args) throws Exception {
        return owner(c).direct(op,args);
    }
    private synchronized JSONObject direct(String op,JSONArray args) throws Exception {
        if (holder!=null) throw new VmHardware.Failure("busy","A visual worker owns the screen.");
        return save(capture(op,args,null));
    }

    // Only the latest delegated JPEG is kept in memory. Save it once on
    // handoff, including a fresh view if repeated changes blocked input.
    synchronized boolean input(PlatformTask job,JSONObject packet) throws Exception {
        checkOwner();
        job.check();
        String op=packet.getString("operation");
        if (session==null || (holder!=null && holder!=job) || (holder==null && !"phone_view".equals(op)))
            throw new IOException("No matching phone session.");
        holder=job;
        pendingFrame=null;
        try {
            pendingFrame=capture(op,packet.getJSONArray("args"),job);
            return false;
        } catch (VmHardware.Failure failure) {
            if (!"stale_view".equals(failure.code)) throw failure;
            pendingFrame=capture("phone_view",new JSONArray().put(0),job);
            return true;
        }
    }
    synchronized void attach(PlatformTask job,JSONObject body) throws Exception {
        checkOwner();job.check();
        if (holder!=job || pendingFrame==null) throw new IOException("Missing delegated screenshot.");
        JSONObject part=body.getJSONArray("input").getJSONObject(0).getJSONArray("content").getJSONObject(1);
        if (!"input_image".equals(part.getString("type"))) throw new IOException("Invalid screenshot request.");
        part.put("image_url","data:image/jpeg;base64,"+Base64.encodeToString(pendingFrame,Base64.NO_WRAP));
        presented=true;
    }
    synchronized JSONObject evidence(PlatformTask job) throws Exception {
        checkOwner();job.check();
        if (holder!=job || pendingFrame==null) throw new IOException("Missing final screen.");
        JSONObject frame=save(pendingFrame);
        release(job);
        return frame;
    }
    synchronized void release(PlatformTask job) {
        if (holder==job) {holder=null;pendingFrame=null;presented=false;}
    }
    // input() can be waiting on the main thread while holding this lock.
    // Invalidate its dispatch guard without waiting for capture to return.
    void cancelDelegate(String turn,long id) {
        PlatformTask job=holder;
        if (job!=null && job.id==id && task.turn.equals(turn)) job.cancel();
    }
    private JSONObject save(byte[] jpeg) throws Exception {
        JSONObject preview=VmViews.saveJpeg(task.root,jpeg,AppShare.WIDTH,AppShare.HEIGHT);
        checkOwner();
        latestImage="data:image/jpeg;base64,"+Base64.encodeToString(jpeg,Base64.NO_WRAP);
        return preview;
    }
    private byte[] capture(String op,JSONArray args,PlatformTask job) throws Exception {
        checkOwner();
        boolean view=op.equals("phone_view"),swipe=op.equals("phone_swipe");
        int count=view?1:swipe?5:3;
        if ((!view && !swipe && !op.equals("phone_tap")) || args.length()!=count)
            throw new VmHardware.Failure("invalid_argument","Invalid phone operation.");
        int wait=VmHardware.integer(args,count-1,0,2500);
        AppShare share=session;
        if (share==null) {
            if (!view) throw new VmHardware.Failure("no_view","Request phone_view(0) and inspect the screenshot first.");
            requireShare();
            share=session;
        }
        if (!view && !presented)
            throw new VmHardware.Failure("no_view","Inspect a fresh phone_view(0) in the next model request before acting.");
        latestImage=null;
        presented=false;
        try {
            if (!view) {
                int x=VmHardware.integer(args,0,0,AppShare.WIDTH-1),y=VmHardware.integer(args,1,0,AppShare.HEIGHT-1);
                int toX=swipe?VmHardware.integer(args,2,0,AppShare.WIDTH-1):x;
                int toY=swipe?VmHardware.integer(args,3,0,AppShare.HEIGHT-1):y;
                if (swipe && x==toX && y==toY) throw new VmHardware.Failure("invalid_argument","Empty swipe.");
                if (!share.localTouch(x,y,toX,toY,()->{checkOwner();if (job!=null) job.check();})) {
                    checkOwner();
                    throw new VmHardware.Failure("stale_view","Screen changed or gesture unavailable. Inspect phone_view(0) before deciding again.");
                }
            }
            if (wait>0) Thread.sleep(wait);
            VmHardware.check();
            if (job!=null) job.check();
            checkOwner();
            byte[] jpeg=share.localView(first);
            first=false;
            VmHardware.check();
            checkOwner();
            if (job!=null) job.check();
            return jpeg;
        } catch (VmHardware.Failure failure) {
            throw failure;
        } catch (Exception failure) {
            if (job!=null && job.cancelled)
                throw new VmHardware.Failure("cancelled","The visual worker was cancelled.");
            end();
            throw new VmHardware.Failure("screen_unavailable","Phone view unavailable or protected. Control stopped. A gesture may have completed.");
        }
    }
}
