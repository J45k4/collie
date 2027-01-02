// One viewer per conversation. Three Firefox guests can run independently.
// An Android share still has exclusive ownership of the display channel.
import "browser-sessions.flex";
import "../container/image.flex";
import "../container/frame.flex";
import "../phone/target.flex";
import "../../lib/phone-guard.flex";
import "images.flex";
import "container-sound.flex";
import "browser-profiles.flex";
global box_viewer=0;
global box_owner=0;
global box_copy=0;
global box_offline=0;
global box_serial=0;
global box_adb_port=0;
global box_linux=0;
global box_web_viewer=0;
global box_cmp=0;
global box_host_automated=0;

fn box_host_linux(automated){
    let here=h_dir(sv_s("engine"));
    if !h_exists("/usr/bin/podman") || !h_exists(h_join(here,"container-device")) ||
       !h_exists(h_join(here,"container-start")) || !syscall(102,0,0,0,0,0,0){return 0;}
    return !automated || (sv_n("fixture_enabled") && h_equal(h_getenv("COLLIE_TEST_CONTAINER"),"1"));
}
fn box_init_shared(automated){
    box_host_automated=automated;
    box_linux=box_host_linux(automated);
    if automated{box_offline=1;}
    if !box_owner{box_owner=alloc(96);store8(box_owner,0);}
    box_copy=ffi_symbol(sh_libc,"memcpy");
    box_cmp=ffi_symbol(sh_libc,"memcmp");
    return 0;
}

fn box_init(argc,argv,automated){
    let arg=sv_option(argc,argv,"--box-fd",0);if !arg{return 0;}
    return box_attach(h_number(arg),sv_option(argc,argv,"--android-device",""),sv_option(argc,argv,"--android-adb-port","5037"),automated);
}
fn box_attach(fd,serial,port,automated){
    box_viewer=box_map(fd,BOX_VIDEO_BYTES);h_close(fd);
    if !box_viewer{return 0;}
    box_linux=!automated || (sv_n("fixture_enabled") && h_equal(h_getenv("COLLIE_TEST_CONTAINER"),"1"));
    if automated{box_offline=1;}
    if phone_target(serial,port) && (!automated || (sv_n("fixture_enabled") && h_equal(h_getenv("COLLIE_TEST_ANDROID"),"1"))){
        box_serial=serial;box_adb_port=port;
    }
    if !box_linux && !box_serial{syscall(11,box_viewer,BOX_VIDEO_BYTES,0,0,0,0);box_viewer=0;return 0;}
    if !box_owner{box_owner=alloc(96);store8(box_owner,0);}else if !bx_count(){store8(box_owner,0);}
    box_copy=ffi_symbol(sh_libc,"memcpy");box_cmp=ffi_symbol(sh_libc,"memcmp");return 0;
}
// Input can arrive while a different worker waits for a new frame. Route
// revocation by the displayed generation, never by the waiting worker.
fn box_interrupt(command,kind){
    let all=h_equal(kind,"box_stop");let one=h_equal(kind,"box_close");
    if !all && !one && !h_equal(kind,"box_take"){return 0;}
    let task=cj_get(cj_get(scm_target(command),"tasks"),"0");
    let opening=h_equal(cj_text(task,"stage"),"opening") && h_equal(cj_text(task,"opening_app"),"browser");
    if !bx_count(){
        if all && opening{scm_cancel_target(command);}
        return 0;
    }
    let id=cj_text(command,"chat_session");if !h_len(id) && scm_hub{id=scm_active();}
    if (h_len(id) && !h_equal(id,box_owner)) || (cj_int(command,"from_web") && bx_private()){return 0;}
    if !all && !bx_matches(command){return 0;}
    let d=bx_current();
    if all{
        if opening || !bx_manual(d) || bx_count()>1{scm_cancel_target(command);}
        let i=1;
        while i<=3{
            let tab=bx_slot(i);i=i+1;
            if bx_proc(tab){
                if bx_src(tab){box_discard_through(bx_src(tab),bx_seq(tab));}
                store64(tab+40,1);
            }
        }
        return 0;
    }
    if bx_src(d){box_discard_through(bx_src(d),bx_seq(d));}
    if task{sh_n(task,"started_browsers",cj_int(task,"started_browsers")|(1<<(box_focus-1)));}
    if !bx_manual(d) && !bx_sibling(d){scm_cancel_target(command);}
    if one{store64(d+40,1);}else{store64(d+48,1);}
    return 0;
}
fn box_status(error){
    let data=bx_facts(j_object());sh_b(data,"box_starting",0);sh_s(data,"box_error",error);
    box_profile_facts(data);
    sh_b(data,"box_sound_ready",box_owned() && box_can_play());sh_b(data,"box_sound",box_owned() && box_player);
    return sv_update(data);
}
// A new selection cannot inherit buffered input or sound. The UI also
// validates the generation in the shared frame header before painting.
fn bx_select(n){
    box_silence();box_focus=n;box_view_revision=0;
    if box_viewer{store64(box_viewer+16,0);}
    if box_web_viewer{store64(box_web_viewer,0);store64(box_web_viewer+8,0);}
    return 0;
}
fn bx_stop_one(d){
    let current=d==bx_current();
    if current{box_silence();}
    let p=bx_proc(d);let src=bx_src(d);
    if p{
        store64(d+40,1);
        if src{box_discard_through(src,bx_seq(d));}
        let proc=load64(p);let input=load64(proc+32);
        if input>=0{h_close(input);store64(proc+32,-1);}
        let end=net_now()+2000;if bx_profile(d){end=end+1200;}
        while !sh_process_pump(p) && net_now()<end{h_sleep(10);}
        sh_process_close(p);
    }
    if src{syscall(11,src,BOX_GUEST_BYTES,0,0,0,0);}
    h_zero(d,96);
    if current{
        let next=bx_sibling(d);if !next{next=1;}
        bx_select(next);
    }
    return 0;
}
fn box_stop(){
    let i=1;
    while i<=3{let d=bx_slot(i);if bx_proc(d) || bx_src(d){bx_stop_one(d);}i=i+1;}
    bx_select(1);
    if box_viewer{store64(box_viewer,0);store64(box_viewer+8,0);}
    return 0;
}
// Only the selected tab can publish pixels or sound. Other tabs keep
// advancing their own capture counters for their respective workers.
fn bx_transfer(d){
    let shared=bx_src(d);if !shared{return 0;}
    let frame=load64(shared);if frame<=0{return 0;}
    let fresh=frame!=bx_seen(d);
    if fresh{store64(d+24,frame);store64(d+32,net_now());}
    if d!=bx_current() || bx_revoked(d){return 0;}
    if box_player{box_play();}
    let src=box_pixels(shared,frame);
    if box_viewer && (fresh || box_view_revision!=bx_generation(d)){
        let sent=load64(box_viewer);
        if sent==load64(box_viewer+8){
            ffi_call(box_copy,box_pixels(box_viewer,sent+1),src,2073600,0,0,0);
            box_view_revision=bx_generation(d);store64(box_viewer+16,box_view_revision);
            store64(box_viewer,sent+1);
        }
    }
    if fresh && box_web_viewer && !bx_private(){
        let sent=load64(box_web_viewer);
        if sent==load64(box_web_viewer+8){
            let changed=!sent || !box_cmp || ffi_call_i32(box_cmp,box_pixels(box_web_viewer,sent),src,2073600,0,0,0)!=0;
            if changed{
                ffi_call(box_copy,box_pixels(box_web_viewer,sent+1),src,2073600,0,0,0);
                store64(box_web_viewer,sent+1);
            }
        }
    }
    return 0;
}
fn box_transfer(){return bx_transfer(bx_current());}
fn box_tick(){
    let i=1;
    while i<=3{
        let d=bx_slot(i);i=i+1;let p=bx_proc(d);
        if p{
            if !bx_owned(d) || bx_revoked(d) || sh_process_pump(p) || net_now()-bx_at(d)>10000{
                let owned=bx_owned(d);let revoked=bx_revoked(d);let phone=bx_phone(d);
                bx_stop_one(d);
                if owned{
                    let error="";
                    if !revoked{
                        error="The desktop ended. Start a fresh session to reconnect.";
                        if phone{error="Android sharing ended. Confirm a new share on your phone to reconnect.";}
                    }
                    box_status(error);
                }
            }else{bx_transfer(d);}
        }
    }
    return 0;
}
fn box_start(phone,whole,profile,from_chat){
    if bx_count(){return box_status("A display is already open.");}
    return bx_start(1,phone,whole,profile,from_chat);
}
fn bx_start(n,phone,whole,profile,from_chat){
    let d=bx_slot(n);let existing=bx_count();
    if !d || bx_proc(d) || (existing && (phone || bx_phone(bx_current()) || !box_owned() || hub_from_web)){
        return box_status("Choose an unused browser in this conversation.");
    }
    if profile{
        let i=1;while i<=3{
            if bx_profile(bx_slot(i))==profile{return box_status("This profile is already open.");}
            i=i+1;
        }
    }
    if (phone && (!box_viewer || !box_serial)) || (!phone && (!box_linux || (!hub_shared && !box_viewer))){return box_status("This display is unavailable in this session.");}
    if profile && (phone || !box_viewer || !box_profile_name(profile)){return box_status("Choose a valid Firefox profile.");}
    let pending=cj_get(sv_get("state"),"pending_execution");
    if from_chat{
        let task=sv_task(0);
        if phone || profile || whole || !sl_app_active(task) || !h_equal(cj_text(task,"stage"),"opening") ||
            !h_equal(cj_text(task,"opening_app"),"browser"){return box_status("The browser request ended.");}
    }else if sv_task(0) || (pending && j_kind(pending)==4){
        return box_status("Finish or stop the current reply before connecting.");
    }
    let here=h_dir(sv_s("engine"));let device=h_join(here,"container-device");let setup=h_join(here,"container-start");
    if !phone && (!h_exists("/usr/bin/podman") || !h_exists(device) || !h_exists(setup) || !syscall(102,0,0,0,0,0,0)){
        return box_status("This feature needs rootless Podman and the Collie desktop package.");
    }
    let path=0;
    if profile{
        path=box_profile_path(profile,1);
        if !path{return box_status("Cannot open private Firefox storage. Check the Collie data folder and its permissions.");}
        let lock=box_profile_lock(path);
        if lock<0{return box_status("Firefox is still using this profile. Try again after it closes.");}
        h_close(lock);
    }
    if !existing && !phone && !profile{let starting=j_object();sh_b(starting,"box_starting",1);sh_s(starting,"box_error","");sv_update(starting);}
    let fd=box_buffer(BOX_GUEST_BYTES);store64(d+8,box_map(fd,BOX_GUEST_BYTES));
    if !bx_src(d){h_close(fd);return box_status("Cannot allocate the desktop display.");}
    let args=0;store64(d+56,phone);store64(d+64,phone && whole);
    store64(d+72,profile);store64(d+48,profile!=0);store64(d+80,from_chat);bx_bind(d);
    let open_firefox=from_chat || existing || (hub_shared && hub_from_web);
    if phone{
        args=h_args(h_join(here,"phone-device"),h_int(fd),box_serial,box_adb_port,0,0);
        if bx_device(d){h_add(args,"device");}
    }
    else{args=box_linux_args(fd,device,setup,path,open_firefox);}
    let id=sh_leaf(sv_s("root"));h_copy(box_owner,id,h_len(id)+1);
    store64(d,sh_process(args,0,"/",fd,-1));h_close(fd);
    if !existing || !from_chat{bx_select(n);}
    if bx_private() && box_web_viewer{store64(box_web_viewer,0);store64(box_web_viewer+8,0); }
    let deadline=net_now()+15000;
    while net_now()<deadline && !bx_revoked(d) && !sv_eof && (!from_chat || !sv_task_cancelled(0)) && !sh_process_pump(bx_proc(d)){
        bx_transfer(d);if d!=bx_current(){box_transfer();}let ready=load64(bx_src(d)+48);
        if bx_seen(d) && (!from_chat || (ready>0 && bx_seen(d)>=ready)){return box_status("");}
        sv_poll_input();cn_pump();h_sleep(10);
    }
    let error="Could not start the desktop. Check rootless Podman and the local desktop image.";
    if from_chat && bx_seen(d){error="Firefox did not open in the guest desktop. Try starting a new session.";}
    if phone{error="No shared window. Check the selected device and choose Share an app in Collie on Android.";}
    if bx_device(d){error="Device sharing is off. Choose Share device in Collie on Android, confirm, then connect again.";}
    if bx_revoked(d) || (from_chat && sv_task_cancelled(0)){error="";}
    bx_stop_one(d);return box_status(error);
}
fn box_linux_args(fd,device,setup,path,from_chat){
    let args=h_args("/usr/bin/podman","run","--rm","--pull=never","--interactive","--userns=keep-id");
    h_add(args,"--cap-drop=ALL");h_add(args,"--cap-add=SYS_CHROOT");h_add(args,"--security-opt=no-new-privileges");
    h_add(args,"--pids-limit=512");h_add(args,"--memory=2g");h_add(args,"--shm-size=256m");
    h_add(args,"--timeout=3600");h_add(args,"--log-driver=none");h_add(args,"--http-proxy=false");h_add(args,h_cat("--name=collie-desktop-",sh_id()));
    if box_offline{h_add(args,"--network=none");}else{h_add(args,"--network=pasta");}
    h_add(args,h_cat("--preserve-fd=",h_int(fd)));h_add(args,h_cat("--env=COLLIE_FRAME_FD=",h_int(fd)));
    h_add(args,h_cat3("--volume=",device,":/demo/device:ro"));
    h_add(args,h_cat3("--volume=",setup,":/demo/start:ro"));
    if from_chat{h_add(args,"--env=COLLIE_OPEN_FIREFOX=1");}
    if path{
        h_add(args,"--env=COLLIE_SAVED_FIREFOX=1");
        h_add(args,h_cat3("--volume=",path,":/home/demo/firefox:rw,nodev,nosuid,noexec"));
    }
    h_add(args,box_image_name());h_add(args,"dbus-run-session");h_add(args,"--");
    h_add(args,"/demo/start");return args;
}
fn box_jpeg(pixels,phone){
    let c=si_context();if !c{return 0;}
    let width=960;let height=540;if phone{width=540;height=960;}
    let image=image_create(c,width,height,0);if !image{return sh_fail("Cannot capture the screen.");}
    ffi_call(box_copy,image_pixels(image),pixels,2073600,0,0,0);
    let jpeg=image_encode_jpeg(c,image,86);image_free(image);
    if !jpeg{return sh_fail("Cannot encode the desktop frame.");}
    return jpeg;
}
fn box_snapshot(d,root){
    let jpeg=box_jpeg(box_pixels(bx_src(d),bx_seen(d)),bx_phone(d));if !jpeg{return 0;}
    return si_store(root,jpeg);
}
fn box_write(d,packet){
    let op=cj_int(packet,"op");let a=cj_int(packet,"a");let b=cj_int(packet,"b");let text=cj_text(packet,"text");
    if op<1 || (!bx_phone(d) && op>6) || h_len(text)>512{return sh_fail("Invalid desktop input.");}
    if bx_phone(d) && !phone_valid(bx_device(d),op,a,b,h_len(text)>0){return sh_fail("Invalid input for the current Android share.");}
    let buf=h_zero(h_take(544),544);store64(d+16,bx_seq(d)+1);
    let seq=bx_seq(d);if bx_phone(d) && bx_manual(d){seq=-seq;}
    store64(buf,seq);store64(buf+8,op);store64(buf+16,a);store64(buf+24,b);h_copy(buf+32,text,h_len(text));
    if syscall(1,load64(load64(bx_proc(d))+32),buf,544,0,0,0)!=544{return sh_fail("Desktop input disconnected.");}
    return 1;
}
fn box_control(command,kind){
    if (hub_from_web && bx_private()) || !bx_matches(command){return 0;}
    let d=bx_current();
    if h_equal(kind,"box_close"){
        if box_owned(){bx_stop_one(d);}
        return box_status("");
    }
    if !bx_connected(d){return 0;}
    if h_equal(kind,"box_select"){
        let n=cj_int(command,"slot");let next=bx_slot(n);
        if hub_from_web || !next || !bx_connected(next) || bx_generation(next)!=cj_int(command,"generation"){return 0;}
        if n!=box_focus{bx_select(n);box_transfer();}
        return box_status("");
    }
    if h_equal(kind,"box_take") || h_equal(kind,"box_release"){
        if bx_profile(d) && h_equal(kind,"box_release"){
            let pending=cj_get(sv_get("state"),"pending_execution");
            if sv_task(0) || (pending && j_kind(pending)==4){
                return box_status("Finish or stop the current reply before sharing Firefox.");
            }
        }
        box_discard_through(bx_src(d),bx_seq(d));
        let take=h_equal(kind,"box_take");
        if !take && bx_manual(d){bx_bind(d);}
        store64(d+48,take);return box_status("");
    }
    let op=cj_int(command,"op");
    if bx_manual(d) && ((op<=5 && (!bx_phone(d) || op!=4)) ||
        (bx_device(d) && (op==8 || (op==7 && cj_int(command,"a")<=6)))){return box_write(d,command);}
    return 0;
}
fn box_input(root,packet){
    let d=bx_current();
    if sg_agent!=0 || bx_count()!=1 || cj_int(sv_task(0),"multi_browser") || !bx_live(d) ||
       !h_equal(root,sv_s("root")) || bx_phone(d)!=cj_int(packet,"phone"){return sh_fail("The requested display is not active in this chat.");}
    return box_exchange(d,root,packet,0);
}
fn box_exchange(d,root,packet,worker){
    if !bx_live(d) || sv_task_cancelled(0) || sv_task_cancelled(worker){return sh_fail("Desktop control stopped.");}
    if !box_write(d,packet){return 0;}
    let op=cj_int(packet,"op");let until=net_now()+5000;
    while net_now()<until{
        sv_poll_input();if !bx_live(d) || sv_eof || sv_task_cancelled(0) || sv_task_cancelled(worker){return sh_fail("Desktop control stopped.");}
        if sh_process_pump(bx_proc(d)){bx_stop_one(d);box_status("The shared screen disconnected.");return sh_fail("The shared screen disconnected.");}
        if load64(bx_src(d)+8)==bx_seq(d){
            bx_transfer(d);if d!=bx_current(){box_transfer();}
            if bx_phone(d) && load64(bx_src(d)+16)==2{
                if worker{return sh_b(j_object(),"stale",1);}
                return sh_fail("The Android target changed or needs a fresh view. Inspect the screen before choosing another action.");
            }
            if !load64(bx_src(d)+16){
                if bx_phone(d){return sh_fail("Android could not perform that action. Check the current app window.");}
                return sh_fail("Unsupported desktop input.");
            }
            if op==6 && !worker{return box_snapshot(d,root);}
            return sh_b(j_object(),"ok",1);
        }
        bx_transfer(d);if d!=bx_current(){box_transfer();}cn_pump();h_sleep(3);
    }
    bx_stop_one(d);box_status("Desktop input timed out.");return sh_fail("Desktop input timed out. Check the last action before retrying.");
}
