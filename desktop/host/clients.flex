// Two local clients, one command queue, one active conversation. The web
// adapter is the only one accepting browser traffic. The other connection
// carries native UI events, including the private viewer/approval descriptors.
import "commands.flex";
import "model-link.flex";
global hub_shared=0;
global hub_server=-1;
global hub_start_lock=-1;
global hub_accept=0;
global hub_hello=0;
global hub_desktop=0;
global hub_web=0;
global hub_only=0;
global hub_from_web=0;
global hub_version=1;
global hub_attached=0;
global hub_until=0;
global hub_fixture=0;
global hub_auth=0;
global hub_environment=0;
global hub_display_memory=0;

// Stable across service arena compaction. Each client owns a stream, an
// incomplete command and a bounded unsent suffix. A stalled client cannot
// block delivery to its sibling or prevent the host from saving a turn.
global HC_INPUT=8388608;
global HC_OUTPUT=33554432;
fn hub_client(){
    let c=alloc(56);store64(c,-1);
    store64(c+8,alloc(HC_INPUT+1));store64(c+24,alloc(HC_OUTPUT));return c;
}
fn hub_ready(c){return c && load64(c)>=0 && !load64(c+48);}
fn hub_flush(c){
    if !hub_ready(c){return 0;}
    let at=load64(c+32);let end=load64(c+40);
    while at<end{
        let n=syscall(1,load64(c),load64(c+24)+at,end-at,0,0,0);
        if n>0{at=at+n;}
        else if n!= -4{
            store64(c+32,at);
            if n!= -11{store64(c+48,1);}
            return 0;
        }
    }
    store64(c+32,0);store64(c+40,0);return 1;
}
fn hub_send(c,packet){
    if !hub_ready(c){return 0;}
    let line=j_dump(packet);let n=h_len(line);let buf=load64(c+24);let end=load64(c+40);
    if end+n+1>HC_OUTPUT && load64(c+32){
        let at=load64(c+32);end=end-at;h_copy(buf,buf+at,end);store64(c+32,0);
    }
    if end+n+1>HC_OUTPUT{store64(c+48,1);return 0;}
    h_copy(buf+end,line,n);store8(buf+end+n,10);store64(c+40,end+n+1);
    return hub_flush(c);
}
fn hub_publish(packet){
    let kind=cj_text(packet,"action");let data=cj_get(packet,"data");
    if !hub_only && h_equal(kind,"update") && data{
        if cj_get(data,"live"){j_set(sv,"last_live",cj_get(data,"live"));}
        if cj_get(data,"status"){j_set(sv,"last_status",cj_get(data,"status"));}
    }
    if hub_only!=2{hub_send(hub_desktop,packet);}
    if hub_only==1 || !hub_ready(hub_web){return 0;}
    let active=!scm_hub || h_equal(scm_id(),scm_active()) || sv_n("chat_opening");
    if !active{return 0;}
    if h_equal(kind,"update"){
        // No native navigation, display handles, workspace or account records.
        let safe=j_object();let keys=cj_get(scm_hub,"web_fields");let i=0;
        while i<j_count(keys){
            let key=j_value(j_at(keys,i));let field=cj_get(data,key);
            if field{j_set(safe,key,field);}i=i+1;
        }
        if cj_get(data,"attachments"){sh_b(safe,"has_attachments",j_count(sh_array(data,"attachments"))>0);}
        if cj_get(data,"steer_id"){
            let run="";if cj_int(sv_task(0),"web"){run=cj_text(data,"steer_id");}
            sh_s(safe,"steer_id",run);
        }
        if box_phone || box_profile{
            if cj_get(safe,"box_running"){sh_b(safe,"box_running",0);}
            if cj_get(safe,"box_manual"){sh_b(safe,"box_manual",0);}
            if cj_get(safe,"box_starting"){sh_b(safe,"box_starting",0);}
            if cj_get(safe,"box_error"){safe=sh_without(safe,"box_error");}
        }
        if !j_count(safe){return 0;}
        if cj_get(safe,"busy") || cj_get(safe,"permission_request") || cj_get(safe,"policy") ||
            cj_get(safe,"session_id") || cj_get(safe,"authenticated") || cj_get(safe,"idle_summary_disabled") ||
            cj_get(safe,"box_running") || cj_get(safe,"box_manual") || cj_get(safe,"box_starting"){hub_version=hub_version+1;}
        packet=sv_request("update");j_set(packet,"data",safe);
    }else if h_equal(kind,"clear"){hub_version=hub_version+1;}
    else if !h_equal(kind,"notice") && !h_equal(kind,"append"){return 0;}
    sh_n(packet,"version",hub_version);return hub_send(hub_web,packet);
}
fn hub_listen(here,fixture,auth){
    let lib=ffi_open(h_join(here,"local.so"));h_assert(lib,"Missing Collie local transport");
    hub_accept=ffi_symbol(lib,"local_accept");hub_hello=alloc(32769);
    hub_fixture=fixture;hub_auth=auth;hub_environment=h_env;
    hub_desktop=hub_client();hub_web=hub_client();
    j_set(scm_hub,"web_fields",j_parse("[\"session_id\",\"authenticated\",\"idle_summary_disabled\",\"busy\",\"reply_thread\",\"status\",\"stream\",\"continuation\",\"script_paused\",\"script_reason\",\"account_busy\",\"cards\",\"sessions\",\"policy\",\"permission_entries\",\"permission_request\",\"box_available\",\"box_running\",\"box_manual\",\"box_starting\",\"box_error\"]"));
    hub_start_lock=syscall(2,h_join(sv_s("data"),".host-start"),0xa0042,384,0,0,0);
    h_assert(hub_start_lock>=0,"Cannot lock Collie startup");
    hub_server=ffi_call_i32(ffi_symbol(lib,"local_listen"),sv_s("data"),0,0,0,0,0);
    h_assert(hub_server>=0 && hub_accept,"Cannot open the private Collie socket");
    hub_until=net_now()+30000;
}
// Rebuild a complete view from the live controller. In particular a client
// joining during a model turn sees the stream and the original prompt ID.
fn hub_snapshot(only){
    hub_only=only;
    sv_emit(sv_request("clear"));
    if only==1 && j_count(sv_get("navigation")){
        let restore=sv_request("restore");j_set(restore,"data",sv_get("navigation"));sv_emit(restore);
    }
    sv_facts();let patch=j_object();
    let live=sv_get("last_live");if live{j_set(patch,"live",live);sh_s(patch,"stream",cj_text(live,"text"));}
    if sv_get("last_status"){j_set(patch,"status",sv_get("last_status"));}
    if h_len(sv_s("last_workers")){j_set(patch,"workers",sj_parse(sv_s("last_workers")));}
    if sv_get("worker_streams"){j_set(patch,"worker_streams",sv_get("worker_streams"));}
    if j_count(patch){sv_update(patch);}
    st_show_prompt();if only==1{sw_load();scm_publish();}
    hub_only=0;
}
// The session environment and viewer strings must survive host compaction.
// Isolate them in a small arena that is released on native disconnect.
fn hub_native(hello,rights){
    let replay=hub_fixture || h_len(cj_text(hello,"replay")) || h_len(h_getenv("COLLIE_HEADLESS"));
    let menu=j_object();
    if h_len(cj_text(hello,"chat-apps")){
        menu=sj_parse(cj_text(hello,"chat-apps"));if !menu || j_kind(menu)!=4{return 0;}
    }
    j_set(sv,"launch_apps",menu);
    sh_b(sv,"linux_apps",!replay && h_equal(cj_text(hello,"linux-apps"),"1"));
    scm_publish();
    let old=h_blocks;let used=h_used;let cap=h_capacity;h_blocks=0;h_used=0;h_capacity=0;
    let display=cj_get(hello,"display");
    let keys=h_args("DISPLAY","WAYLAND_DISPLAY","XAUTHORITY","XDG_SESSION_TYPE","XDG_CURRENT_DESKTOP","HYPRLAND_INSTANCE_SIGNATURE");
    let i=0;
    while i<h_count(keys){
        let key=h_at(keys,i);let value=cj_text(display,key);i=i+1;
        if h_len(value) && h_len(value)<4096{h_setenv(key,value);}
    }
    let video=load64(rights+8);
    if video>=0{
        let serial=cj_text(hello,"android-device");let port=cj_text(hello,"android-adb-port");
        box_attach(video,h_slice(serial,h_len(serial)),h_slice(port,h_len(port)),replay);
    }
    hub_display_memory=h_blocks;h_blocks=old;h_used=used;h_capacity=cap;
    let channel=load64(rights);if channel>=0 && replay{h_close(channel);channel=-1;}
    sb_remote=channel;return 1;
}
fn hub_native_close(){
    sb_disconnect();
    if box_proc && (box_phone || box_profile || !hub_ready(hub_web)){box_stop();}
    ct_shutdown();
    if box_viewer{syscall(11,box_viewer,BOX_VIDEO_BYTES,0,0,0,0);}
    box_viewer=0;box_linux=box_host_linux(box_host_automated);box_serial=0;box_adb_port=0;box_offline=box_host_automated;
    j_set(sv,"launch_apps",j_object());sh_b(sv,"linux_apps",0);scm_publish();
    let old=h_blocks;let used=h_used;let cap=h_capacity;
    h_env=hub_environment;h_blocks=hub_display_memory;h_reset(0);hub_display_memory=0;
    h_blocks=old;h_used=used;h_capacity=cap;
}
fn hub_refuse(fd,rights){
    h_close(load64(rights));h_close(load64(rights+8));h_close(fd);return 0;
}
fn hub_fresh_chat(){
    // The host may have kept working while the native window was closed.
    // In that case attach to the live turn or its pending approval instead.
    let state=sv_get("state");
    let pending=cj_get(state,"pending_execution");let effect=cj_get(state,"pending");
    if j_count(sv_tasks()) || j_count(scm_queue()) || c_flag(sv_get("login_view"),"running") ||
       box_owned() || (pending && j_kind(pending)==4) || (effect && j_kind(effect)==4){return 0;}
    let nav=sv_get("navigation");
    if !j_count(sh_array(state,"messages")) && !j_count(sh_array(state,"archive")) &&
       !j_count(sh_array(state,"cards")) && !j_count(sh_array(sv,"attachments")) &&
       !h_len(cj_text(nav,"draft")){return 0;}
    // Open through the normal session switch so projects, drafts and the
    // old chat's pending summary stay with their respective conversations.
    return scm_open(0,sv_s("project_id"),0,1);
}
fn hub_join(){
    let rights=h_take(24);let fd=ffi_call_i32(hub_accept,hub_server,hub_hello,rights,net_now(),0,0);
    if fd<0{return 0;}
    let hello=sj_parse(hub_hello);let view=cj_text(hello,"view");
    let desktop=h_equal(view,"desktop");let c=hub_web;if desktop{c=hub_desktop;}
    if (!desktop && !h_equal(view,"web")) || cj_int(hello,"protocol")!=1 || load64(c)>=0 ||
        (!desktop && load64(rights)>=0) ||
        (hub_fixture && !h_equal(hub_fixture,cj_text(hello,"fixture"))) || (!hub_fixture && cj_get(hello,"fixture")) ||
        (cj_get(hello,"auth") && (!hub_auth || !h_equal(hub_auth,cj_text(hello,"auth")))){
        return hub_refuse(fd,rights);
    }
    if desktop && !hub_native(hello,rights){return hub_refuse(fd,rights);}
    if !desktop && load64(rights+8)>=0{
        let vfd=load64(rights+8);store64(rights+8,-1);
        box_web_viewer=box_map(vfd,BOX_VIDEO_BYTES);h_close(vfd);
        if !box_web_viewer{return hub_refuse(fd,rights);}
    }
    // Switch before attaching the new client. Its first snapshot should
    // contain only the selected chat, even if the previous one was very long.
    if desktop && cj_int(hello,"fresh_chat"){hub_fresh_chat();}
    store64(c,fd);store64(c+16,0);store64(c+32,0);store64(c+40,0);store64(c+48,0);
    if !desktop{sh_s(scm_hub,"phone_origin",cj_text(hello,"phone_origin"));}
    hub_attached=1;se=0;let only=2;if desktop{only=1;}
    hub_snapshot(only);se=0;return 1;
}
fn hub_web_valid(command){
    return cj_int(command,"web_version")==hub_version && h_equal(cj_text(command,"chat_session"),scm_active());
}
fn hub_conflict(){
    let packet=sv_request("notice");sh_s(packet,"text","The conversation changed. Check the latest messages and try again.");
    sh_n(packet,"version",hub_version);hub_send(hub_web,packet);return 0;
}
fn hub_command(c,command){
    if !command || j_kind(command)!=4{store64(c+48,1);return 0;}
    let kind=cj_text(command,"kind");
    if c==hub_web{
        sh_b(command,"from_web",1);
        if mr_kind(command){return scm_enqueue(command);}
        if h_equal(kind,"box_input"){
            if box_owned() && !box_revoked && !box_phone && !box_profile && box_manual &&
               h_equal(cj_text(command,"chat_session"),scm_active()){
                return sv_enqueue_input(command);
            }
            return 0;
        }
        if !hub_web_valid(command){return hub_conflict();}
        if !h_len(kind) || h_has(kind,"|") ||
            !h_has("|submit|steer|cancel|idle_summary_setting|permission_decision|permission|new_session|open_session|refresh_account|resume_main|discard_script|box_start|box_stop|box_take|box_release|",h_cat3("|",kind,"|")){
            return hub_conflict();
        }
        if (h_equal(kind,"box_stop") || h_equal(kind,"box_take") || h_equal(kind,"box_release")) && (box_phone || box_profile){
            return hub_conflict();
        }
    }else if cj_get(command,"web_version") || cj_get(command,"from_web"){return 0;}
    return sv_enqueue_input(command);
}
fn hub_read(c){
    if !hub_ready(c){return 0;}
    hub_flush(c);
    let buf=load64(c+8);let used=load64(c+16);
    let n=syscall(0,load64(c),buf+used,HC_INPUT-used,0,0,0);
    if n<=0{
        if n!= -11 && n!= -4{store64(c+48,1);}
        return 0;
    }
    let start=0;let at=used;used=used+n;
    while at<used{
        if load8(buf+at)==10{
            store8(buf+at,0);hub_command(c,sj_parse(buf+start));start=at+1;
        }
        at=at+1;
    }
    if start{used=used-start;h_copy(buf,buf+start,used);}
    if used>=HC_INPUT{store64(c+48,1);}
    store64(c+16,used);return 1;
}
fn hub_drop(c){
    if load64(c)<0 || !load64(c+48){return 0;}
    if c==hub_desktop{hub_native_close();}
    if c==hub_web{mr_close();sh_s(scm_hub,"phone_origin","");}
    if c==hub_web && box_web_viewer{
        syscall(11,box_web_viewer,BOX_VIDEO_BYTES,0,0,0,0);box_web_viewer=0;
    }
    h_close(load64(c));store64(c,-1);
    syscall(28,load64(c+8),HC_INPUT+1,4,0,0,0);
    syscall(28,load64(c+24),HC_OUTPUT,4,0,0,0);
    return 1;
}
fn hub_cycle(){
    // Only attach/detach between commands, never inside an engine callback.
    if !j_count(scm_queue()){
        // Keep the last stream open through the final save and lease release.
        // Its EOF tells a restarting frontend that the store can be reopened.
        if hub_ready(hub_desktop) || hub_ready(hub_web){
            hub_drop(hub_desktop);hub_drop(hub_web);
        }
        hub_join();
        if !hub_ready(hub_web) && !hub_ready(hub_desktop) && (hub_attached || net_now()>hub_until){
            // A first connect and the last disconnect may cross. Serialize
            // the final accept with startup, keeping the lock until exit.
            if syscall(73,hub_start_lock,6,0,0,0,0){return 0;}
            if hub_join(){syscall(73,hub_start_lock,8,0,0,0,0);return 0;}
            sv_eof=1;sh_b(scm_hub,"closing",1);sh_b(sv,"closing",1);
        }
    }
}
fn hub_poll_slot(slot,c){
    let flags=1;if load64(c+40)>load64(c+32){flags=5;}
    store64(slot,(load64(c)&0xffffffff)|(flags<<32));
}
fn hub_wait(delay){
    store64(sv_idle_poll,hub_server|(1<<32));hub_poll_slot(sv_idle_poll+8,hub_desktop);hub_poll_slot(sv_idle_poll+16,hub_web);
    syscall(7,sv_idle_poll,3,delay,0,0,0);
}
fn hub_dispatch(command){
    if !cj_int(command,"from_web"){
        if h_equal(cj_text(command,"kind"),"phone_pair"){return mr_manage(1);}
        if h_equal(cj_text(command,"kind"),"phone_revoke"){return mr_manage(0);}
        return scm_dispatch(command);
    }
    if mr_kind(command){
        let result=mr_dispatch(command);se=0;scm_publish();return result;
    }
    if h_equal(cj_text(command,"kind"),"box_input"){
        hub_from_web=1;let ok=scm_dispatch(command);hub_from_web=0;return ok;
    }
    if !hub_web_valid(command){return hub_conflict();}
    if h_equal(cj_text(command,"kind"),"submit") && j_count(sh_array(sv,"attachments")){
        let msg=sv_request("notice");sh_s(msg,"text","Remove or send the pending desktop attachment first.");
        hub_send(hub_web,msg);return 0;
    }
    hub_from_web=1;let ok=scm_dispatch(command);hub_from_web=0;return ok;
}
fn hub_close(){
    mr_close();
    if hub_server>=0{
        h_close(hub_server);hub_server=-1;syscall(87,h_join(sv_s("data"),".host.sock"),0,0,0,0,0);
    }
}
