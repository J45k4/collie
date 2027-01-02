// The desktop stream and paired media viewer share the renderer, never
// a producer or a control channel. Only the service can reach guest input.
import "frame.flex";
import "../phone/target.flex";
global cd_box_shared=0;
global cd_phone_serial=0;
global cd_box_phone=0;
global cd_box_device=0;
global cd_box_drag=0;
global cd_box_slot=0;
global cd_box_generation=0;
global cd_box_painted=0;
global cd_linux_available=0;
global cd_box_armed=0;
global cd_box_manual=0;
global cd_box_chat=0;
global cd_box_session=0;
fn cd_box_connect(args,argc,argv,here){
    if cd_chat_tabs || cd_has_option(argc,argv,"--service") || !h_exists(h_join(here,"container-device")){return 0;}
    let automated=cd_has_option(argc,argv,"--fixture") || cd_has_option(argc,argv,"--events") || cd_has_option(argc,argv,"--hidden") || cd_has_option(argc,argv,"--frames") || h_len(h_getenv("COLLIE_HEADLESS"));
    let fixture=cd_has_option(argc,argv,"--fixture");
    cd_linux_available=!automated || (fixture && h_equal(h_getenv("COLLIE_TEST_CONTAINER"),"1"));
    // Never auto-select an attached phone or consult a real pairing in a replay.
    let serial=cd_option(argc,argv,"--android-device","");
    let port=cd_option(argc,argv,"--android-adb-port","5037");
    if !automated && !h_len(serial){
        let home=h_getenv("XDG_DATA_HOME");if !h_len(home){home=h_join(h_getenv("HOME"),".local/share");}
        let data=cd_option(argc,argv,"--data",h_join(home,"collie"));
        let path=h_join(data,"android-device.json");
        let st=sh_stat(path,0);
        // The user selects a device. Reject links and files writable by others.
        if load8(data)==47 && st && (load64(st+24)&0xf012)==0x8000 &&
            (load64(st+28)&0xffffffff)==syscall(102,0,0,0,0,0,0){
            // Same bounded, regular-file-only read as a local stream profile.
            let raw=ls_read(path,256);
            if raw{
                let target=sj_parse(raw);
                serial=cj_text(target,"serial");port=h_int(cj_int(target,"port"));
            }
        }
    }
    if phone_target(serial,port) && h_exists(h_join(here,"phone-device")) &&
        (!automated || (fixture && h_equal(h_getenv("COLLIE_TEST_ANDROID"),"1"))){
        cd_phone_serial=serial;h_add(args,"--android-device");h_add(args,serial);h_add(args,"--android-adb-port");h_add(args,port);
    }
    if !cd_linux_available && !cd_phone_serial{return 0;}
    let fd=box_buffer(BOX_VIDEO_BYTES);cd_box_shared=box_map(fd,BOX_VIDEO_BYTES);
    if !cd_box_shared{if fd>=0{h_close(fd);}return 0;}
    cd_box_session=alloc(96);h_inherit_fd2=fd;h_add(args,"--box-fd");h_add(args,h_int(fd));return 0;
}
fn cd_box_tag(command){
    if cd_box_generation{sh_n(command,"box_slot",cd_box_slot);sh_n(command,"box_generation",cd_box_generation);}
    return command;
}
fn cd_box_effect(command){
    if !cd_box_shared{return 0;}
    let kind=cj_text(command,"kind");cd_box_tag(command);
    if h_equal(kind,"box_input"){
        if cd_box_device && cd_box_manual && cd_box_painted{
            j_set(command,"chat_session",j_string(cd_box_session));return cd_send(command);
        }
        return 0;
    }
    if h_equal(kind,"box_select") || h_equal(kind,"box_close") || h_equal(kind,"box_sound") || h_equal(kind,"box_take") || h_equal(kind,"box_release"){return cd_send(command);}
    let arm=h_equal(kind,"box_arm");let start=arm || h_equal(kind,"box_start");
    if start{
        let id=cu_s("session_id");if h_len(id)>95 || !cu_box_visible(cu_state){return 0;}
        cd_box_phone=h_equal(cu_s("mini_open"),"android");
        if (cd_box_phone && !cd_phone_serial) || (!cd_box_phone && !cd_linux_available){return 0;}
        sh_b(command,"phone",cd_box_phone);
        cd_box_chat=cu_n("chat_active");h_copy(cd_box_session,id,h_len(id)+1);
    }
    cd_box_armed=start;if arm{return 0;}return cd_send(command);
}
fn cd_box_visible(state){
    let generation=cj_int(state,"box_generation");
    if generation!=cd_box_generation{
        cd_box_slot=cj_int(state,"box_slot");cd_box_generation=generation;
        cd_box_painted=0;cd_box_drag=0;cd_box_motion=0;
        if ud_focus && cd_box_surface(ud_s(ud_focus,"source")){ud_set_focus(0);}
        let node=ud_find("media-surface");
        if node && cd_box_surface(ud_s(node,"source")) && load64(node+160){
            gui_texture_close(load64(node+160));store64(node+160,0);ud_dirty=1;
        }
    }
    cd_box_device=cd_box_armed && cd_box_phone && cj_int(state,"box_running") && cj_int(state,"phone_device");
    cd_box_manual=cd_box_armed && cj_int(state,"box_running") && cj_int(state,"box_manual");
    if !cd_box_device || !cd_box_manual{cd_box_drag=0;}
    if !cd_box_manual{
        cd_box_motion=0;
        if ud_focus && cd_box_surface(ud_s(ud_focus,"source")){ud_set_focus(0);}
    }
    if !cd_box_armed{return 0;}
    if !cu_box_visible(state) || cd_box_phone!=h_equal(cj_text(state,"mini_open"),"android") || cd_box_chat!=cj_int(state,"chat_active") || !h_equal(cd_box_session,cj_text(state,"session_id")){
        cd_box_armed=0;cd_box_manual=0;let command=j_object();j_set(command,"kind",j_string("box_stop"));j_set(command,"chat_session",j_string(cd_box_session));return cd_send(command);
    }
    if !cj_int(state,"box_running") && !cj_int(state,"box_starting"){cd_box_armed=0;}
    return 0;
}
fn cd_box_tick(){
    if !cd_box_armed{return 0;}
    cd_box_flush_move();let frame=load64(cd_box_shared);
    if frame>0 && frame!=load64(cd_box_shared+8){
        // Discard a pending previous frame even when its state update
        // arrived late. Input stays off until this selection is painted.
        if !cd_box_generation || load64(cd_box_shared+16)!=cd_box_generation{store64(cd_box_shared+8,frame);}
        else if cd_media_frame(cd_box_shared,frame){cd_box_painted=1;}
    }
    return 0;
}
