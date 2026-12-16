// Service side. Only command metadata and the bounded exit report cross the
// engine protocol. Decisions and passwords never enter the JSON command queue.
global sb_admin=0;
global sb_phase=0;
global sb_visible=0;
global sb_pump=0;
fn sb_init(here,fd,profile,automated){
    if !fd{return 0;}
    let lib=ffi_open(h_join(here,"admin.so"));
    if lib && ffi_call(ffi_symbol(lib,"admin_init"),h_number(fd),here,profile,automated,0,0){
        sb_admin=lib;sb_pump=ffi_symbol(lib,"admin_pump");return 1;
    }
    h_close(h_number(fd));
    if h_len(profile){h_die("Cannot open the private approvals profile or listener.");}
    return 0;
}
fn sb_field(index){return ffi_call(ffi_symbol(sb_admin,"admin_field"),index,0,0,0,0,0);}
fn sb_publish(){
    let view=j_object();
    if sb_phase && sb_phase!=4{
        sh_n(view,"id",ffi_call(ffi_symbol(sb_admin,"admin_id"),0,0,0,0,0,0));
        sh_n(view,"phase",sb_phase);sh_s(view,"machine",sb_field(0));sh_s(view,"argv",sb_field(1));
        sh_s(view,"reason",sb_field(2));sh_s(view,"owner",sb_field(5));
    }
    // A window-wide modal is needed even if its owning chat is in the background.
    let packet=sv_request("update");let data=j_object();j_set(data,"admin_request",view);
    j_set(packet,"data",data);h_print(1,j_dump(packet));h_print(1,"\n");sb_visible=sb_phase;
    return 0;
}
fn sb_tick(){
    if sb_admin{
        sb_phase=ffi_call(sb_pump,0,0,0,0,0,0);
        if sb_phase!=sb_visible && sb_phase!=4{sb_publish();}
    }
    return 0;
}
fn sb_stop(){
    ffi_call(ffi_symbol(sb_admin,"admin_end"),0,0,0,0,0,0);
    sb_phase=0;if sb_visible && !sv_eof{sb_publish();}return 0;
}
fn sb_start(task,command){
    let signal=cj_get(command,"signal");let args=sh_array(signal,"argv");let packed=h_buffer();let i=0;
    while i<j_count(args){
        let item=j_at(args,i);if j_kind(item)!=2{return sh_fail("Invalid sudo argument.");}
        let value=j_value(item);h_append(packed,value,h_len(value)+1);i=i+1;
    }
    if !sb_admin || cj_int(task,"id") || !ffi_call(ffi_symbol(sb_admin,"admin_begin"),h_data(packed),h_size(packed),cj_text(signal,"reason"),0,0,0){
        return st_next(task,"admin_result",sh_s(j_object(),"error","Administrator request unavailable, invalid or another approval is pending."));
    }
    sh_s(task,"stage","admin");sb_tick();sv_update(sh_s(j_object(),"status","Waiting for administrator approval…"));return 1;
}
fn sb_result(task){
    if sb_phase==4{
        let result=j_object();
        sh_s(result,"report",h_slice(sb_field(3),h_len(sb_field(3))));
        sh_s(result,"error",h_slice(sb_field(4),h_len(sb_field(4))));
        sb_stop();st_next(task,"admin_result",result);
    }
    return 0;
}
