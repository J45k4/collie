// The desktop stream and paired media viewer share the renderer, never
// a producer or a control channel. Only the service can reach guest input.
import "frame.flex";
global cd_box_shared=0;
global cd_box_armed=0;
global cd_box_manual=0;
global cd_box_chat=0;
global cd_box_session=0;
fn cd_box_connect(args,argc,argv,here){
    if cd_chat_tabs || cd_has_option(argc,argv,"--service") || !h_exists(h_join(here,"container-device")){return 0;}
    let automated=cd_has_option(argc,argv,"--fixture") || cd_has_option(argc,argv,"--events") || cd_has_option(argc,argv,"--hidden") || cd_has_option(argc,argv,"--frames") || h_len(h_getenv("COLLIE_HEADLESS"));
    if automated && (!cd_has_option(argc,argv,"--fixture") || !h_equal(h_getenv("COLLIE_TEST_CONTAINER"),"1")){return 0;}
    let fd=box_buffer(BOX_VIDEO_BYTES);cd_box_shared=box_map(fd,BOX_VIDEO_BYTES);
    if !cd_box_shared{if fd>=0{h_close(fd);}return 0;}
    cd_box_session=alloc(96);h_inherit_fd2=fd;h_add(args,"--box-fd");h_add(args,h_int(fd));return 0;
}
fn cd_box_effect(command){
    if !cd_box_shared{return 0;}
    let kind=cj_text(command,"kind");
    if h_equal(kind,"box_sound") || h_equal(kind,"box_take") || h_equal(kind,"box_release"){return cd_send(command);}
    let start=h_equal(kind,"box_start");
    if start{
        let id=cu_s("session_id");if h_len(id)>95 || !cu_box_visible(cu_state){return 0;}
        cd_box_chat=cu_n("chat_active");h_copy(cd_box_session,id,h_len(id)+1);
    }
    cd_box_armed=start;return cd_send(command);
}
fn cd_box_visible(state){
    cd_box_manual=cd_box_armed && cj_int(state,"box_running") && cj_int(state,"box_manual");
    if !cd_box_manual{
        cd_box_motion=0;
        if ud_focus && h_equal(ud_s(ud_focus,"source"),"resource:collie/stream/container"){ud_set_focus(0);}
    }
    if !cd_box_armed{return 0;}
    if !cu_box_visible(state) || cd_box_chat!=cj_int(state,"chat_active") || !h_equal(cd_box_session,cj_text(state,"session_id")){
        cd_box_armed=0;cd_box_manual=0;let command=j_object();j_set(command,"kind",j_string("box_stop"));j_set(command,"chat_session",j_string(cd_box_session));return cd_send(command);
    }
    if !cj_int(state,"box_running") && !cj_int(state,"box_starting"){cd_box_armed=0;}
    return 0;
}
fn cd_box_tick(){
    if !cd_box_armed{return 0;}
    cd_box_flush_move();let frame=load64(cd_box_shared);
    if frame>0 && frame!=load64(cd_box_shared+8){cd_media_frame(cd_box_shared,frame);}
    return 0;
}
