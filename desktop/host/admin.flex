// Service side. Only command metadata and the bounded exit report cross the
// engine protocol. Decisions and passwords never enter the JSON command queue.
global sb_admin=0;
global sb_phase=0;
global sb_visible=0;
global sb_pump=0;
global sb_remote=-1;
global sb_serial=0;
global sb_active=0;
global sb_buffer=0;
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
fn sb_view(){
    let view=j_object();
    if sb_phase && sb_phase!=4{
        sh_n(view,"id",ffi_call(ffi_symbol(sb_admin,"admin_id"),0,0,0,0,0,0));
        sh_n(view,"phase",sb_phase);sh_s(view,"machine",sb_field(0));sh_s(view,"argv",sb_field(1));
        sh_s(view,"reason",sb_field(2));sh_s(view,"owner",sb_field(5));
    }
    return view;
}
fn sb_publish(){
    let packet=sv_request("update");let data=j_object();j_set(data,"admin_request",sb_view());
    j_set(packet,"data",data);h_print(1,j_dump(packet));h_print(1,"\n");sb_visible=sb_phase;
}
fn sb_begin(signal){
    let args=sh_array(signal,"argv");let packed=h_buffer();let i=0;
    while i<j_count(args){
        let item=j_at(args,i);if j_kind(item)!=2{return 0;}
        let value=j_value(item);h_append(packed,value,h_len(value)+1);i=i+1;
    }
    return sb_admin && ffi_call(ffi_symbol(sb_admin,"admin_begin"),h_data(packed),h_size(packed),cj_text(signal,"reason"),0,0,0);
}
fn sb_report(){
    let result=j_object();
    sh_s(result,"report",h_slice(sb_field(3),h_len(sb_field(3))));
    sh_s(result,"error",h_slice(sb_field(4),h_len(sb_field(4))));return result;
}
// Local SOCK_SEQPACKET. This is separate from the broker's existing
// decision/password socket. No authentication data is relayed here.
fn sb_send(fd,packet){
    let raw=j_dump(packet);let n=h_len(raw);
    return n<65536 && syscall(44,fd,raw,n,0x4040,0,0)==n;
}
fn sb_receive(fd){
    if !sb_buffer{sb_buffer=alloc(65536);}
    let n=syscall(45,fd,sb_buffer,65536,0x60,0,0);
    if n== -11 || n== -4{return 0;}
    if n<=0 || n>=65536{return -1;}
    store8(sb_buffer+n,0);let item=sj_parse(sb_buffer);if !item || j_kind(item)!=4{return -1;}return item;
}
fn sb_adapter(fd,auth,profile){
    if fd<3 || fd==h_number(auth) || syscall(72,fd,2,1,0,0,0){return 1;}
    if !sb_init(h_dir(h_real("/proc/self/exe")),auth,profile,0){return 1;}
    let poll=h_take(8);let base=h_mark();let id=0;
    while 1{
        h_reset(base);store64(poll,fd|(1<<32));let delay=1000;if id || h_len(profile){delay=20;}
        syscall(7,poll,1,delay,0,0,0);let req=sb_receive(fd);
        if req== -1{sb_stop();return 0;}
        if req{
            let ticket=cj_int(req,"ticket");
            if id && ticket==id && c_flag(req,"stop"){
                ffi_call(ffi_symbol(sb_admin,"admin_end"),0,0,0,0,0,0);id=0;sb_visible=0;
            }else if !id && ticket && cj_get(req,"signal"){
                if sb_begin(cj_get(req,"signal")){id=ticket;}
                else{
                    let denied=sh_n(j_object(),"ticket",ticket);
                    j_set(denied,"result",sh_s(j_object(),"error","Administrator request unavailable or invalid."));
                    if !sb_send(fd,denied){return 1;}
                }
            }
        }
        sb_phase=ffi_call(sb_pump,0,0,0,0,0,0);
        if id && sb_phase!=sb_visible{
            let reply=sh_n(j_object(),"ticket",id);
            if sb_phase==4{
                j_set(reply,"result",sb_report());ffi_call(ffi_symbol(sb_admin,"admin_end"),0,0,0,0,0,0);id=0;sb_phase=0;
            }else{j_set(reply,"view",sb_view());}
            if !sb_send(fd,reply){sb_stop();return 1;}
            sb_visible=sb_phase;
        }
    }
}
fn sb_disconnect(){
    h_close(sb_remote);sb_remote=-1;
    if sb_active && !cj_get(scm_hub,"approval_result"){
        j_set(scm_hub,"approval_result",sh_s(j_object(),"error","Desktop disconnected. Check for partial effects."));
    }
}
fn sb_show(view){
    let packet=sv_request("update");let data=j_object();j_set(data,"admin_request",view);
    j_set(packet,"data",data);hub_send(hub_desktop,packet);
}
fn sb_tick(){
    if sb_remote>=0{
        let reply=sb_receive(sb_remote);
        if reply== -1{sb_disconnect();sb_show(j_object());}
        else if reply && sb_active && cj_int(reply,"ticket")==sb_active{
            if cj_get(reply,"result"){j_set(scm_hub,"approval_result",cj_get(reply,"result"));}
            else if cj_get(reply,"view"){sb_show(cj_get(reply,"view"));}
        }
    }else if sb_admin{
        sb_phase=ffi_call(sb_pump,0,0,0,0,0,0);
        if sb_phase!=sb_visible && sb_phase!=4{sb_publish();}
    }
    return 0;
}
fn sb_stop(){
    if sb_active{
        if sb_remote>=0{sb_send(sb_remote,sh_b(sh_n(j_object(),"ticket",sb_active),"stop",1));}
        sb_active=0;scm_hub=sh_without(scm_hub,"approval_result");sb_show(j_object());return 0;
    }
    if sb_admin{ffi_call(ffi_symbol(sb_admin,"admin_end"),0,0,0,0,0,0);}
    sb_phase=0;if sb_visible && !sv_eof{sb_publish();}return 0;
}
fn sb_start(task,command){
    let signal=cj_get(command,"signal");let ok=0;
    if !cj_int(task,"id") && !cj_int(task,"web") && !sb_active{
        if sb_remote>=0{
            sb_serial=sb_serial+1;let packet=sh_n(j_object(),"ticket",sb_serial);j_set(packet,"signal",signal);
            ok=sb_send(sb_remote,packet);if ok{sb_active=sb_serial;}
        }else if sb_admin{ok=sb_begin(signal);}
    }
    if !ok{return st_next(task,"admin_result",sh_s(j_object(),"error","Administrator request unavailable, invalid or another approval is pending."));}
    sh_s(task,"stage","admin");sb_tick();sv_update(sh_s(j_object(),"status","Waiting for administrator approval…"));return 1;
}
fn sb_result(task){
    let result=0;
    if sb_active{result=cj_get(scm_hub,"approval_result");}
    else if sb_phase==4{result=sb_report();}
    if result{sb_stop();st_next(task,"admin_result",result);}
    return 0;
}
