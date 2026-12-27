// One display at a time, owned by a single conversation. Both the Linux
// window and Android connection share a viewer. Only a disposable Linux
// browser can be started by the foreground chat.
import "../container/image.flex";
import "../container/frame.flex";
import "../phone/target.flex";
import "../../lib/phone-guard.flex";
import "images.flex";
import "container-sound.flex";
import "browser-profiles.flex";
global box_viewer=0;
global box_proc=0;
global box_source=0;
global box_owner=0;
global box_seq=0;
global box_seen=0;
global box_at=0;
global box_copy=0;
global box_offline=0;
global box_revoked=0;
global box_manual=0;
global box_phone=0;
global box_device=0;
global box_serial=0;
global box_adb_port=0;
global box_linux=0;
global box_profile=0;
global box_from_chat=0;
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
    if !box_owner{box_owner=alloc(96);store8(box_owner,0);}else if !box_proc{store8(box_owner,0);}
    box_copy=ffi_symbol(sh_libc,"memcpy");box_cmp=ffi_symbol(sh_libc,"memcmp");return 0;
}
fn box_owned(){return box_proc && h_equal(sh_leaf(sv_s("root")),box_owner);}
fn box_connected(){return box_owned() && !box_revoked && box_seen>0 && (!scm_hub || h_equal(scm_active(),box_owner));}
fn box_live(){return !box_manual && box_connected();}
// Revoke automation as soon as the button event arrives, including during
// a screen wait. A later handoff requires a new chat request.
fn box_interrupt(command,kind){
    if !h_equal(kind,"box_stop") && !h_equal(kind,"box_take"){return 0;}
    if !box_proc{
        // The panel can be closed while its acknowledgement is in the pipe.
        let task=cj_get(cj_get(scm_target(command),"tasks"),"0");
        if h_equal(cj_text(task,"stage"),"opening") && h_equal(cj_text(task,"opening_app"),"browser"){
            scm_cancel_target(command);
        }
        return 0;
    }
    let id=cj_text(command,"chat_session");if !h_len(id) && scm_hub{id=scm_active();}
    if h_len(id) && !h_equal(id,box_owner){return 0;}
    if box_source{box_discard_through(box_source,box_seq);}
    if !box_manual{scm_cancel_target(command);}
    if h_equal(kind,"box_stop"){box_revoked=1;}else{box_manual=1;}
    return 0;
}
fn box_status(running,error){
    let data=j_object();sh_b(data,"box_running",running);sh_b(data,"box_manual",running && box_manual);sh_b(data,"box_starting",0);sh_s(data,"box_error",error);
    sh_b(data,"phone_device",running && box_phone && box_device);
    let profile=0;if running{profile=box_profile;}
    sh_n(data,"box_profile",profile);box_profile_facts(data);
    sh_b(data,"box_sound_ready",running && box_can_play());sh_b(data,"box_sound",running && box_player);
    return sv_update(data);
}
fn box_stop(){
    box_silence();
    if box_proc{
        box_revoked=1;
        if box_phone && box_source{box_discard_through(box_source,box_seq);}
        let proc=load64(box_proc);let input=load64(proc+32);
        if input>=0{h_close(input);store64(proc+32,-1);}
        let end=net_now()+2000;if box_profile{end=end+1200;}
        while !sh_process_pump(box_proc) && net_now()<end{h_sleep(10);}
        sh_process_close(box_proc);box_proc=0;
    }
    if box_source{syscall(11,box_source,BOX_GUEST_BYTES,0,0,0,0);box_source=0;}
    if box_viewer{store64(box_viewer,0);store64(box_viewer+8,0);}
    if box_web_viewer{store64(box_web_viewer,0);store64(box_web_viewer+8,0);}
    box_seen=0;box_seq=0;box_manual=0;box_phone=0;box_device=0;box_profile=0;box_from_chat=0;return 0;
}
// Keep guest-owned pages out of the window process. Only copy a completed
// fixed-size frame, and drop superseded frames if the renderer is behind.
fn box_transfer(){
    if box_player{box_play();}
    let frame=load64(box_source);
    if frame>0 && frame!=box_seen{
        let src=box_pixels(box_source,frame);
        if box_viewer{
            let sent=load64(box_viewer);
            if sent==load64(box_viewer+8){
                ffi_call(box_copy,box_pixels(box_viewer,sent+1),src,2073600,0,0,0);
                store64(box_viewer,sent+1);
            }
        }
        if box_web_viewer && !box_phone && !box_profile{
            let sent=load64(box_web_viewer);
            if sent==load64(box_web_viewer+8){
                let changed=!sent || !box_cmp || ffi_call_i32(box_cmp,box_pixels(box_web_viewer,sent),src,2073600,0,0,0)!=0;
                if changed{
                    ffi_call(box_copy,box_pixels(box_web_viewer,sent+1),src,2073600,0,0,0);
                    store64(box_web_viewer,sent+1);
                }
            }
        }
        box_seen=frame;box_at=net_now();
    }
    return 0;
}
fn box_tick(){
    if !box_proc{return 0;}
    if !box_owned() || box_revoked || sh_process_pump(box_proc) || net_now()-box_at>10000{
        let owned=box_owned();let revoked=box_revoked;let phone=box_phone;
        box_stop();
        if owned && !revoked{
            if phone{box_status(0,"Android sharing ended. Confirm a new share on your phone to reconnect.");}
            else{box_status(0,"The desktop ended. Start a fresh session to reconnect.");}
        }
        return 0;
    }
    box_transfer();return 0;
}
fn box_start(phone,whole,profile,from_chat){
    if (phone && (!box_viewer || !box_serial)) || (!phone && (!box_linux || (!hub_shared && !box_viewer))){return box_status(0,"This display is unavailable in this session.");}
    if box_proc{return box_status(box_owned(),"A display is already open.");}
    if profile && (phone || !box_viewer || !box_profile_name(profile)){return box_status(0,"Choose a valid Firefox profile.");}
    let pending=cj_get(sv_get("state"),"pending_execution");
    if from_chat{
        let task=sv_task(0);
        if phone || profile || whole || !sl_app_active(task) || !h_equal(cj_text(task,"stage"),"opening") ||
            !h_equal(cj_text(task,"opening_app"),"browser"){return box_status(0,"The browser request ended.");}
    }else if sv_task(0) || (pending && j_kind(pending)==4){
        return box_status(0,"Finish or stop the current reply before connecting.");
    }
    let here=h_dir(sv_s("engine"));let device=h_join(here,"container-device");let setup=h_join(here,"container-start");
    if !phone && (!h_exists("/usr/bin/podman") || !h_exists(device) || !h_exists(setup) || !syscall(102,0,0,0,0,0,0)){
        return box_status(0,"This feature needs rootless Podman and the Collie desktop package.");
    }
    let path=0;
    if profile{
        path=box_profile_path(profile,1);
        if !path{return box_status(0,"Cannot open private Firefox storage. Check the Collie data folder and its permissions.");}
        let lock=box_profile_lock(path);
        if lock<0{return box_status(0,"Firefox is still using this profile. Try again after it closes.");}
        h_close(lock);
    }
    if !phone && !profile{let starting=j_object();sh_b(starting,"box_starting",1);sh_s(starting,"box_error","");sv_update(starting);}
    let fd=box_buffer(BOX_GUEST_BYTES);box_source=box_map(fd,BOX_GUEST_BYTES);
    if !box_source{h_close(fd);return box_status(0,"Cannot allocate the desktop display.");}
    let args=0;box_phone=phone;box_device=phone && whole;
    box_profile=profile;box_manual=profile!=0;box_from_chat=from_chat;
    let open_firefox=from_chat || (hub_shared && hub_from_web);
    if phone{
        args=h_args(h_join(here,"phone-device"),h_int(fd),box_serial,box_adb_port,0,0);
        if box_device{h_add(args,"device");}
    }
    else{args=box_linux_args(fd,device,setup,path,open_firefox);}
    let id=sh_leaf(sv_s("root"));h_copy(box_owner,id,h_len(id)+1);box_revoked=0;
    box_proc=sh_process(args,0,"/",fd,-1);h_close(fd);
    let deadline=net_now()+15000;
    while net_now()<deadline && !box_revoked && !sv_eof && (!from_chat || !sv_task_cancelled(0)) && !sh_process_pump(box_proc){
        box_transfer();let ready=load64(box_source+48);
        if box_seen && (!from_chat || (ready>0 && box_seen>=ready)){return box_status(1,"");}
        sv_poll_input();cn_pump();h_sleep(10);
    }
    let error="Could not start the desktop. Check rootless Podman and the local desktop image.";
    if from_chat && box_seen{error="Firefox did not open in the guest desktop. Try starting a new session.";}
    if phone{error="No shared window. Check the selected device and choose Share an app in Collie on Android.";}
    if box_device{error="Device sharing is off. Choose Share device in Collie on Android, confirm, then connect again.";}
    if box_revoked || (from_chat && sv_task_cancelled(0)){error="";}
    box_stop();return box_status(0,error);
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
fn box_snapshot(root){
    let jpeg=box_jpeg(box_pixels(box_source,box_seen),box_phone);if !jpeg{return 0;}
    return si_store(root,jpeg);
}
fn box_write(packet){
    let op=cj_int(packet,"op");let a=cj_int(packet,"a");let b=cj_int(packet,"b");let text=cj_text(packet,"text");
    if op<1 || (!box_phone && op>6) || h_len(text)>512{return sh_fail("Invalid desktop input.");}
    if box_phone && !phone_valid(box_device,op,a,b,h_len(text)>0){return sh_fail("Invalid input for the current Android share.");}
    let buf=h_zero(h_take(544),544);box_seq=box_seq+1;
    let seq=box_seq;if box_phone && box_manual{seq=-seq;}
    store64(buf,seq);store64(buf+8,op);store64(buf+16,a);store64(buf+24,b);h_copy(buf+32,text,h_len(text));
    if syscall(1,load64(load64(box_proc)+32),buf,544,0,0,0)!=544{return sh_fail("Desktop input disconnected.");}
    return 1;
}
fn box_control(command,kind){
    if hub_from_web && (box_phone || box_profile){return 0;}
    if !box_connected(){return 0;}
    if h_equal(kind,"box_take") || h_equal(kind,"box_release"){
        if box_profile && h_equal(kind,"box_release"){
            let pending=cj_get(sv_get("state"),"pending_execution");
            if sv_task(0) || (pending && j_kind(pending)==4){
                return box_status(1,"Finish or stop the current reply before sharing Firefox.");
            }
        }
        if box_phone{box_discard_through(box_source,box_seq);}
        box_manual=h_equal(kind,"box_take");return box_status(1,"");
    }
    let op=cj_int(command,"op");
    if box_manual && ((op<=5 && (!box_phone || op!=4)) ||
        (box_device && (op==8 || (op==7 && cj_int(command,"a")<=6)))){return box_write(command);}
    return 0;
}
fn box_input(root,packet){
    if sg_agent!=0 || !box_live() || !h_equal(root,sv_s("root")) || box_phone!=cj_int(packet,"phone"){return sh_fail("The requested display is not active in this chat.");}
    return box_exchange(root,packet,0);
}
fn box_exchange(root,packet,worker){
    if !box_live() || sv_task_cancelled(0) || sv_task_cancelled(worker){return sh_fail("Desktop control stopped.");}
    if !box_write(packet){return 0;}
    let op=cj_int(packet,"op");let until=net_now()+5000;
    while net_now()<until{
        sv_poll_input();if !box_live() || sv_eof || sv_task_cancelled(0) || sv_task_cancelled(worker){return sh_fail("Desktop control stopped.");}
        if sh_process_pump(box_proc){box_stop();box_status(0,"The shared screen disconnected.");return sh_fail("The shared screen disconnected.");}
        if load64(box_source+8)==box_seq{
            box_transfer();
            if box_phone && load64(box_source+16)==2{
                if worker{return sh_b(j_object(),"stale",1);}
                return sh_fail("The Android target changed or needs a fresh view. Inspect the screen before choosing another action.");
            }
            if !load64(box_source+16){
                if box_phone{return sh_fail("Android could not perform that action. Check the current app window.");}
                return sh_fail("Unsupported desktop input.");
            }
            if op==6 && !worker{return box_snapshot(root);}
            return sh_b(j_object(),"ok",1);
        }
        box_transfer();cn_pump();h_sleep(3);
    }
    box_stop();box_status(0,"Desktop input timed out.");return sh_fail("Desktop input timed out. Check the last action before retrying.");
}
