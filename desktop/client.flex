// Both Linux frontends attach to one per-user host. The owner of a view
// can close it without cancelling work in the other view.
import "host/system.flex";
global cl_socket=-1;
global cl_started=0;
global cl_approval=0;

fn cl_home(){
    let base=h_getenv("XDG_DATA_HOME");
    if !h_len(base){base=h_join(h_getenv("HOME"),".local/share");}
    return h_join(base,"collie");
}
fn cl_start(here,data,fixture,auth){
    let exe=h_join(here,"service-native");
    let args=h_args(exe,"--shared","--multi-chat","--data",data,0);
    if fixture{h_add(args,"--fixture");h_add(args,fixture);}
    if auth{h_add(args,"--auth");h_add(args,auth);}
    // The host receives capabilities at attachment, never by inheritance.
    let admin=h_inherit_fd;let video=h_inherit_fd2;h_inherit_fd=-1;h_inherit_fd2=-1;
    let proc=h_spawn(args,"","/");h_inherit_fd=admin;h_inherit_fd2=video;
    h_close(load64(proc+40));cl_started=load64(proc);return proc;
}
fn cl_connect(here,data,hello,fixture,auth){
    h_mkdir(data);
    let lib=ffi_open(h_join(here,"local.so"));h_assert(lib,"Missing Collie local transport");
    let join=ffi_symbol(lib,"local_join");h_assert(join,"Wrong Collie local transport");
    if fixture{fixture=h_real(fixture);sh_s(hello,"fixture",fixture);}
    if auth{auth=h_absolute(auth);sh_s(hello,"auth",auth);}
    sh_n(hello,"protocol",1);
    let text=j_dump(hello);
    // Serialize a cold start so a simultaneous desktop + web launch does
    // not race to open the store or attach to a half-initialized host.
    let lock=syscall(2,h_join(data,".host-start"),0xa0042,384,0,0,0);
    h_assert(lock>=0 && !syscall(73,lock,2,0,0,0,0),"Cannot lock Collie startup");
    let fd=ffi_call_i32(join,data,text,h_len(text),h_inherit_fd,h_inherit_fd2,0);
    if fd== -1{
        let proc=cl_start(here,h_real(data),fixture,auth);
        let deadline=net_now()+30000;let status=h_take(8);let errors=load64(proc+48);
        let buffer=h_take(4096);
        while fd== -1 && net_now()<deadline{
            let n=syscall(0,errors,buffer,4096,0,0,0);if n>0{h_write(2,buffer,n);}
            if syscall(61,cl_started,status,1,0,0,0)==cl_started{cl_started=0;deadline=0;}
            else{h_sleep(10);}
            fd=ffi_call_i32(join,data,text,h_len(text),h_inherit_fd,h_inherit_fd2,0);
        }
        h_close(errors);
    }
    h_close(lock);
    h_assert(fd>=0,"Cannot join Collie. Check the installation and private data directory (mode 0700).");
    cl_socket=fd;return fd;
}
fn cl_disconnect(){
    if cl_socket<0{return 0;}
    // Flush queued draft changes before closing the last connection. Never
    // terminate a host that may still serve another client.
    syscall(48,cl_socket,1,0,0,0,0);
    let buffer=h_take(8192);let poll=h_take(8);store64(poll,cl_socket|(1<<32));
    let end=net_now()+5500;
    while net_now()<end{
        let n=syscall(0,cl_socket,buffer,8192,0,0,0);
        if n== -11{syscall(7,poll,1,50,0,0,0);}
        else if !n || (n<0 && n!= -4){end=0;}
    }
    h_close(cl_socket);cl_socket=-1;
    if cl_approval{
        let until=net_now()+1500;
        while net_now()<until && load64(cl_approval+8)== -999{h_pump(cl_approval,10);}
        h_stop(cl_approval);cl_approval=0;
    }
    if cl_started{syscall(61,cl_started,buffer,1,0,0,0);cl_started=0;}
    return 0;
}
// The standard service runs with NoNewPrivileges. Keep the existing private
// approval broker a direct child of the GUI, with its own password channel.
// Only a second, metadata-only socket is handed to the shared host.
fn cl_approvals(here,hello){
    if h_inherit_fd<0{return 0;}
    let auth=h_inherit_fd;h_inherit_fd=-1;
    if cj_get(hello,"replay") || h_len(h_getenv("COLLIE_HEADLESS")){h_close(auth);return 0;}
    let pair=h_take(8);
    if syscall(53,1,0x80805,0,pair,0,0)<0{h_close(auth);return 0;}
    let video=h_inherit_fd2;h_inherit_fd=auth;h_inherit_fd2=load64(pair)>>32;
    let args=h_args(h_join(here,"service-native"),"--approval-client",h_int(h_inherit_fd2),h_int(auth),cj_text(hello,"approvals"),0);
    cl_approval=h_spawn(args,"","/");h_close(auth);h_close(h_inherit_fd2);
    h_inherit_fd=load64(pair)&0xffffffff;h_inherit_fd2=video;
    return 1;
}
fn cl_desktop(here,args,argc,argv){
    let hello=sh_s(j_object(),"view","desktop");let i=1;
    // Only the native window requests a fresh chat. Starting the web service
    // or reconnecting a browser must not change the active conversation.
    if !cd_has_option(argc,argv,"--multi-chat") && !cd_has_option(argc,argv,"--resume"){
        sh_b(hello,"fresh_chat",1);
    }
    while i<h_count(args){
        let key=h_at(args,i);i=i+1;
        if h_equal(key,"--chat-apps") || h_equal(key,"--linux-apps") || h_equal(key,"--replay") ||
            h_equal(key,"--approvals") || h_equal(key,"--android-device") || h_equal(key,"--android-adb-port"){
            sh_s(hello,key+2,h_at(args,i));i=i+1;
        }
    }
    // A boot-time host doesn't have the desktop session's display yet.
    let keys=h_args("DISPLAY","WAYLAND_DISPLAY","XAUTHORITY","XDG_SESSION_TYPE","XDG_CURRENT_DESKTOP","HYPRLAND_INSTANCE_SIGNATURE");
    let display=j_object();i=0;
    while i<h_count(keys){
        let key=h_at(keys,i);let value=h_getenv(key);if h_len(value){sh_s(display,key,value);}i=i+1;
    }
    j_set(hello,"display",display);
    if cd_has_option(argc,argv,"--fixture"){sh_s(hello,"replay","1");}
    cl_approvals(here,hello);hello=sh_without(hello,"approvals");
    let data=cd_option(argc,argv,"--data",cl_home());
    let fd=cl_connect(here,data,hello,cd_option(argc,argv,"--fixture",0),cd_option(argc,argv,"--auth",0));
    // The desktop poll set also accepts the existing stdio test adapter.
    let streams=h_zero(h_take(56),56);store64(streams+32,fd);store64(streams+40,fd);store64(streams+48,-1);
    return streams;
}
