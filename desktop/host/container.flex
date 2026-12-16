// An explicit user action creates one disposable container for the current
// conversation. Neither host credentials nor a control endpoint enter the VM.
import "../container/image.flex";
import "../container/frame.flex";
import "images.flex";
import "container-sound.flex";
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

fn box_init(argc,argv,automated){
    let arg=sv_option(argc,argv,"--box-fd",0);if !arg{return 0;}
    let fd=h_number(arg);box_viewer=box_map(fd,BOX_VIDEO_BYTES);h_close(fd);
    if !box_viewer{return 0;}
    // Event replays cannot start an internet-enabled desktop.
    if automated{
        if !sv_n("fixture_enabled") || !h_equal(h_getenv("COLLIE_TEST_CONTAINER"),"1"){box_viewer=0;return 0;}
        box_offline=1;
    }
    box_owner=alloc(96);store8(box_owner,0);
    box_copy=ffi_symbol(sh_libc,"memcpy");return 0;
}
fn box_owned(){return box_proc && h_equal(sh_leaf(sv_s("root")),box_owner);}
fn box_connected(){return box_owned() && !box_revoked && box_seen>0 && (!scm_hub || h_equal(scm_active(),box_owner));}
fn box_live(){return !box_manual && box_connected();}
// Revoke automation as soon as the button event arrives, including during
// a screen wait. A later handoff requires a new chat request.
fn box_interrupt(command,kind){
    if !box_proc || (!h_equal(kind,"box_stop") && !h_equal(kind,"box_take")){return 0;}
    let id=cj_text(command,"chat_session");if !h_len(id) && scm_hub{id=scm_active();}
    if h_len(id) && !h_equal(id,box_owner){return 0;}
    if !box_manual{scm_cancel_target(command);}
    if h_equal(kind,"box_stop"){box_revoked=1;}else{box_manual=1;}
    return 0;
}
fn box_status(running,error){
    let data=j_object();sh_b(data,"box_running",running);sh_b(data,"box_manual",running && box_manual);sh_b(data,"box_starting",0);sh_s(data,"box_error",error);
    sh_b(data,"box_sound_ready",running && box_can_play());sh_b(data,"box_sound",running && box_player);
    return sv_update(data);
}
fn box_stop(){
    box_silence();
    if box_proc{
        box_revoked=1;
        let proc=load64(box_proc);let input=load64(proc+32);
        if input>=0{h_close(input);store64(proc+32,-1);}
        let end=net_now()+2000;
        while !sh_process_pump(box_proc) && net_now()<end{h_sleep(10);}
        sh_process_close(box_proc);box_proc=0;
    }
    if box_source{syscall(11,box_source,BOX_GUEST_BYTES,0,0,0,0);box_source=0;}
    if box_viewer{store64(box_viewer,0);store64(box_viewer+8,0);}
    box_seen=0;box_seq=0;box_manual=0;return 0;
}
// Keep guest-owned pages out of the window process. Only copy a completed
// fixed-size frame, and drop superseded frames if the renderer is behind.
fn box_transfer(){
    if box_player{box_play();}
    let frame=load64(box_source);
    if frame>0 && frame!=box_seen{
        let sent=load64(box_viewer);
        if sent==load64(box_viewer+8){
            ffi_call(box_copy,box_pixels(box_viewer,sent+1),box_pixels(box_source,frame),2073600,0,0,0);
            store64(box_viewer,sent+1);
        }
        box_seen=frame;box_at=net_now();
    }
    return 0;
}
fn box_tick(){
    if !box_proc{return 0;}
    if !box_owned() || box_revoked || sh_process_pump(box_proc) || net_now()-box_at>10000{
        let owned=box_owned();let revoked=box_revoked;
        box_stop();
        if owned && !revoked{box_status(0,"The desktop ended. Start a fresh session to reconnect.");}
        return 0;
    }
    box_transfer();return 0;
}
fn box_start(){
    if !box_viewer{return box_status(0,"Container desktops are unavailable in this session.");}
    if box_proc{return box_status(box_owned(),"A desktop is already open.");}
    let pending=cj_get(sv_get("state"),"pending_execution");
    if sv_task(0) || (pending && j_kind(pending)==4){
        return box_status(0,"Finish or stop the current reply before starting a desktop.");
    }
    let here=h_dir(sv_s("engine"));let device=h_join(here,"container-device");let setup=h_join(here,"container-start");
    if !h_exists("/usr/bin/podman") || !h_exists(device) || !h_exists(setup) || !syscall(102,0,0,0,0,0,0){
        return box_status(0,"This feature needs rootless Podman and the Collie desktop package.");
    }
    let fd=box_buffer(BOX_GUEST_BYTES);box_source=box_map(fd,BOX_GUEST_BYTES);
    if !box_source{h_close(fd);return box_status(0,"Cannot allocate the desktop display.");}
    let args=h_args("/usr/bin/podman","run","--rm","--pull=never","--interactive","--userns=keep-id");
    h_add(args,"--cap-drop=ALL");h_add(args,"--cap-add=SYS_CHROOT");h_add(args,"--security-opt=no-new-privileges");
    h_add(args,"--pids-limit=512");h_add(args,"--memory=2g");h_add(args,"--shm-size=256m");
    h_add(args,"--timeout=3600");h_add(args,"--log-driver=none");h_add(args,"--http-proxy=false");h_add(args,h_cat("--name=collie-desktop-",sh_id()));
    if box_offline{h_add(args,"--network=none");}else{h_add(args,"--network=pasta");}
    h_add(args,h_cat("--preserve-fd=",h_int(fd)));h_add(args,h_cat("--env=COLLIE_FRAME_FD=",h_int(fd)));
    h_add(args,h_cat3("--volume=",device,":/demo/device:ro"));
    h_add(args,h_cat3("--volume=",setup,":/demo/start:ro"));
    h_add(args,box_image_name());h_add(args,"dbus-run-session");h_add(args,"--");
    h_add(args,"/demo/start");
    let id=sh_leaf(sv_s("root"));h_copy(box_owner,id,h_len(id)+1);box_revoked=0;
    box_proc=sh_process(args,0,"/",fd,-1);h_close(fd);
    let deadline=net_now()+12000;
    while net_now()<deadline && !box_revoked && !sv_eof && !sh_process_pump(box_proc){
        box_transfer();if box_seen{return box_status(1,"");}
        sv_poll_input();cn_pump();h_sleep(10);
    }
    let error="Could not start the desktop. Check rootless Podman and the local desktop image.";
    if box_revoked{error="";}
    box_stop();return box_status(0,error);
}
fn box_snapshot(root){
    let c=si_context();if !c{return 0;}
    let image=image_create(c,960,540,0);if !image{return sh_fail("Cannot capture the desktop.");}
    ffi_call(box_copy,image_pixels(image),box_pixels(box_source,box_seen),2073600,0,0,0);
    let jpeg=image_encode_jpeg(c,image,86);image_free(image);
    if !jpeg{return sh_fail("Cannot encode the desktop frame.");}
    return si_store(root,jpeg);
}
fn box_write(packet){
    let op=cj_int(packet,"op");let a=cj_int(packet,"a");let b=cj_int(packet,"b");let text=cj_text(packet,"text");
    if op<1 || op>6 || h_len(text)>512{return sh_fail("Invalid desktop input.");}
    let buf=h_zero(h_take(544),544);box_seq=box_seq+1;
    store64(buf,box_seq);store64(buf+8,op);store64(buf+16,a);store64(buf+24,b);h_copy(buf+32,text,h_len(text));
    if syscall(1,load64(load64(box_proc)+32),buf,544,0,0,0)!=544{return sh_fail("Desktop input disconnected.");}
    return 1;
}
fn box_control(command,kind){
    if !box_connected(){return 0;}
    if h_equal(kind,"box_take") || h_equal(kind,"box_release"){
        box_manual=h_equal(kind,"box_take");return box_status(1,"");
    }
    if box_manual && cj_int(command,"op")<=5{return box_write(command);}
    return 0;
}
fn box_input(root,packet){
    if sg_agent!=0 || !box_live() || !h_equal(root,sv_s("root")){return sh_fail("Start a container desktop in this chat first.");}
    if !box_write(packet){return 0;}
    let op=cj_int(packet,"op");let until=net_now()+5000;
    while net_now()<until{
        sv_poll_input();if !box_live() || sv_eof || sv_task_cancelled(0){return sh_fail("Desktop control stopped.");}
        if sh_process_pump(box_proc){box_stop();box_status(0,"The desktop disconnected.");return sh_fail("The desktop disconnected.");}
        if load64(box_source+8)==box_seq{
            box_transfer();
            if !load64(box_source+16){return sh_fail("Unsupported desktop input.");}
            if op==6{return box_snapshot(root);}
            return sh_b(j_object(),"ok",1);
        }
        box_transfer();cn_pump();h_sleep(3);
    }
    box_stop();box_status(0,"Desktop input timed out.");return sh_fail("Desktop input timed out. Check the last action before retrying.");
}
