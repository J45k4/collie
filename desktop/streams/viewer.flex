// The desktop window owns the two local viewer workers. Only the public
// catalog and playback status enter UI state. Private profiles go to the
// worker on stdin, and a bounded anonymous mapping carries the latest frame.
import "config.flex";
import "clip.flex";
global cd_media_tool=0;
global cd_media_file=0;
global cd_media_temporary=0;
global cd_media_replay=0;
global cd_media_rows=0;
global cd_media_record=0;
global cd_media_picker=0;
global cd_media_changed=0;
global cd_media_error=0;
global cd_media_chat=0;
fn cd_media_fail(message){cd_media_error=message;cd_media_changed=1;return 0;}
fn cd_media_catalog(addition,forget){
    let saved="";
    if cd_media_temporary{saved=cd_media_temporary;}
    else if h_exists(cd_media_file){
        let st=sh_stat(cd_media_file,0);
        if !st || (load64(st+24)&63) || (load64(st+28)&0xffffffff)!=syscall(102,0,0,0,0,0,0){return 0;}
        saved=ls_read(cd_media_file,65536);if !saved{return 0;}
    }
    return stream_catalog(saved,addition,forget);
}
fn cd_media_load(file,forget){
    let text="";
    if file{text=ls_read(file,8192);if !text{return cd_media_fail("Choose a viewer.colliestream pairing file.");}}
    let catalog=cd_media_catalog(text,forget);
    if !catalog{return cd_media_fail("Could not read the pairing. Pair up to four devices.");}
    if file || h_len(forget){
        let profiles=j_dump(j_get(catalog,"profiles"));
        if cd_media_temporary{h_copy(cd_media_temporary,profiles,h_len(profiles)+1);}
        else if !sh_atomic(cd_media_file,profiles,h_len(profiles)){return cd_media_fail("Could not save your stream pairings.");}
    }
    let rows=j_dump(j_get(catalog,"rows"));h_assert(h_len(rows)<=65536,"Too many paired streams");
    h_copy(cd_media_rows,rows,h_len(rows)+1);cd_media_changed=1;return 1;
}
fn cd_media_init(argc,argv,here,root){
    let binary=h_join(here,"collie-stream");
    if !h_exists(binary) || !h_exists(h_join(here,"media.so")) || cd_chat_tabs{return 0;}
    cd_clip_init();cd_media_tool=binary;cd_media_record=h_zero(h_take(96),96);
    cd_media_rows=h_take(65537);h_copy(cd_media_rows,"[]",3);
    let home=h_getenv("XDG_DATA_HOME");if !h_len(home){home=h_join(h_getenv("HOME"),".local/share");}
    let data=cd_option(argc,argv,"--data",h_join(home,"collie"));
    if load8(data)!=47{data=h_join(root,data);}
    cd_media_file=h_join(data,"stream-pairings.json");
    // A replay must never start a real feed from the user's saved catalog.
    let profile=cd_option(argc,argv,"--stream-profile",0);
    cd_media_replay=cd_has_option(argc,argv,"--events") || cd_has_option(argc,argv,"--fixture") || h_len(h_getenv("COLLIE_HEADLESS"));
    if profile || cd_media_replay{
        cd_media_temporary=h_take(65537);h_copy(cd_media_temporary,"[]",3);
    }
    if !profile{cd_media_load(0,"");return 0;}
    let i=1;while i<argc{
        if h_equal(load64(argv+i*8),"--stream-profile"){
            i=i+1;h_assert(i<argc,"--stream-profile requires a pairing file");
            if !cd_media_load(load64(argv+i*8),""){return 0;}
        }
        i=i+1;
    }
    return 0;
}
fn cd_media_facts(data){
    if !cd_media_tool{return 0;}
    sh_b(data,"streams_ready",1);cd_clip_facts(data);
    if !cd_ready || cd_media_changed{
        j_set(data,"media_sources",j_parse(cd_media_rows));
        if cd_media_error{sh_s(data,"media_error",cd_media_error);cd_media_error=0;}
        let i=0;while i<2{
            let record=cd_media_record+i*48;let key="media_video";if i{key="media_audio";}
            sh_n(data,key,load64(record+32));sh_n(data,h_cat(key,"_live"),load64(record+24));i=i+1;
        }
        cd_media_changed=0;
    }
    return 0;
}
fn cd_media_cancel(record){
    if load64(record){
        cd_clip_cancel();sh_process_close(load64(record));syscall(11,load64(record+8),load64(record+16),0,0,0,0);
        h_zero(record,48);cd_media_changed=1;
    }
    return 0;
}
fn cd_media_stop(){
    if !cd_media_tool{return 0;}
    cd_clip_cancel();cd_media_cancel(cd_media_record);cd_media_cancel(cd_media_record+48);
    if cd_media_picker{sh_process_close(cd_media_picker);cd_media_picker=0;}
    return 0;
}
fn cd_media_visible(state){
    if !cd_media_tool{return 0;}
    cd_sound_visible(state);
    if !cu_media_visible(state) || cd_media_chat!=cj_int(state,"chat_active"){cd_media_stop();}
    if cd_clip_active && (!h_equal(cj_text(state,"session_id"),cd_clip_session) || !h_equal(cj_text(state,"project_id"),cd_clip_project)){cd_clip_cancel();}
    cd_media_chat=cj_int(state,"chat_active");return 0;
}
fn cd_media_effect(command){
    if cd_media_tool && h_equal(cj_text(command,"kind"),"media_listen"){return cd_sound_toggle();}
    if !cd_media_tool || !cu_media_visible(cu_state){return 0;}
    let kind=cj_text(command,"kind");
    if h_equal(kind,"media_clip"){return cd_clip_begin();}
    if h_equal(kind,"media_clip_cancel"){return cd_clip_cancel();}
    if h_equal(kind,"media_stop"){return cd_media_stop();}
    if h_equal(kind,"media_remove"){cd_media_stop();return cd_media_load(0,cj_text(command,"host"));}
    if h_equal(kind,"media_pair"){
        cd_media_stop();
        if cd_media_replay{return cd_media_fail("Pairing is unavailable during replay.");}
        let picker=h_executable("zenity");
        if !h_has(picker,"/"){return cd_media_fail("Install Zenity or open Collie with --stream-profile FILE.");}
        cd_media_picker=sh_process(h_args(picker,"--file-selection","--title=Pair stream device","--file-filter=Collie streams | *.colliestream","--file-filter=All files | *",0),"",0,-1,-1);return 0;
    }
    let record=cd_media_record;let medium="video";let bytes=4147264;
    if h_equal(kind,"media_audio"){record=record+48;medium="audio";bytes=160064;}
    else if !h_equal(kind,"media_video"){return 0;}
    cd_clip_cancel();cd_media_cancel(record);
    let id=cj_int(command,"selected");if !id{return 0;}
    let catalog=cd_media_catalog("","");
    if !catalog || id!=cj_int(command,"id") || !stream_target(catalog,command){
        return cd_media_fail("Stream sources changed. Pair again.");
    }
    let fd=syscall(319,"Collie playback",1,0,0,0,0);
    if fd<3 || syscall(77,fd,bytes,0,0,0,0)!=0{h_close(fd);return cd_media_fail("Could not allocate the stream buffer.");}
    let shared=syscall(9,0,bytes,3,1,fd,0);
    if shared<=0{h_close(fd);return cd_media_fail("Could not map the stream buffer.");}
    let args=h_args(cd_media_tool,"view",h_int(fd),cj_text(command,"source"),medium,0);
    let worker=sh_process(args,j_dump(stream_endpoint(catalog,id)),0,fd,-1);h_close(fd);
    store64(record,worker);store64(record+8,shared);store64(record+16,bytes);store64(record+32,id);
    sh_process_pump(worker);return 0;
}
fn cd_media_frame(shared,frame){
    let node=ud_find("media-surface");
    if !node && cd_media_chat{node=ud_find(cm_key(cd_media_chat,"media-surface"));}
    if !node || !h_starts(ud_s(node,"source"),"resource:collie/stream/"){return 0;}
    let width=960;let height=540;
    if h_equal(ud_s(node,"source"),"resource:collie/stream/android"){
        if shared!=cd_box_shared || !cd_box_phone{return 0;}
        width=540;height=960;
    }
    let texture=load64(node+160);let canvas=gui__canvas(ud_window);if !canvas{return 0;}
    let renderer=load64(canvas+8);let pixels=shared+64+((frame-1)%2)*2073600;
    if gui__native{
        if texture{if !gr_texture_patch(renderer,texture,0,0,width,height,pixels){return 0;}}
        else{texture=gr_texture(renderer,width,height,pixels,0,1);}
    }else{
        if !texture{texture=gui__call("SDL_CreateTexture",renderer,0x16762004,1,width,height,0);}
        if texture && gui__int("SDL_UpdateTexture",texture,0,pixels,width*4,0,0)!=0{
            gui_texture_close(texture);store64(node+160,0);return 0;
        }
    }
    if !texture{return 0;}
    store64(node+160,texture);store64(node+208,width);store64(node+216,height);store64(shared+8,frame);ud_dirty=1;return 1;
}
fn cd_media_tick(){
    if !cd_media_tool || !cd_ready{return 0;}
    if cd_media_picker && sh_process_pump(cd_media_picker){
        let proc=load64(cd_media_picker);let path=h_trim(h_out(proc));
        if !h_status(proc) && load8(path)==47{cd_media_load(path,"");}
        sh_process_close(cd_media_picker);cd_media_picker=0;
    }
    let i=0;while i<2{
        let record=cd_media_record+i*48;
        if load64(record){
            if sh_process_pump(load64(record)){
                cd_media_cancel(record);
                if i{cd_media_fail("Audio disconnected. Check the source and network.");}
                else{cd_media_fail("Video disconnected. Check the source and network.");}
            }else{
                let shared=load64(record+8);let frame=load64(shared);
                if frame && !load64(record+24){store64(record+24,1);cd_media_changed=1;}
                if !i && frame && frame!=load64(shared+8) && !cd_media_frame(shared,frame){
                    cd_media_cancel(record);cd_media_fail("Could not display video.");
                }
            }
        }
        i=i+1;
    }
    if cd_sound_worker && sh_process_pump(cd_sound_worker){
        cd_sound_failed=h_status(load64(cd_sound_worker))!=0;cd_sound_stop();
    }
    if cd_clip_active{cd_clip_tick();}
    if cd_media_changed{
        let request=j_object();sh_s(request,"action","update");cd_update(request);
    }
    return 0;
}
fn cd_media_wait(wait){
    if !cd_media_tool{return wait;}
    if load64(cd_media_record) && wait>16{return 16;}
    if (load64(cd_media_record+48) || cd_media_picker || cd_media_changed || cd_sound_worker) && wait>80{return 80;}
    return wait;
}
