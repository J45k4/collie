// Process sampling and private Wayland session helpers for native tests.
import "qa.flex";
fn qy_keys(){
    return qa_words("XDG_RUNTIME_DIR WAYLAND_DISPLAY SWAYSOCK DBUS_SESSION_BUS_ADDRESS XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME XDG_DATA_DIRS LD_LIBRARY_PATH");
}
fn qy_base(path){let n=h_len(path);while n>0 && load8(path+n-1)!=47{n=n-1;}return path+n;}
fn qy_session(path,private){
    let config=qa_load(path);let runtime=j_s(config,"XDG_RUNTIME_DIR");let display=j_s(config,"WAYLAND_DISPLAY");
    let info=qa_stat(runtime);
    h_assert((load64(info+24)&65535)==0x41c0 && ((load64(info+24)>>32)&0xffffffff)==syscall(102,0,0,0,0,0,0),"Wayland runtime must be a private directory owned by this user");
    if private{h_assert(h_starts(qy_base(runtime),"fs-ime-"),"Use a disposable test compositor");}
    h_assert(!h_has(display,"/") && (load64(qa_stat(h_join(runtime,display))+24)&0xf000)==0xc000,"Expected a local Wayland socket");
    let keys=qy_keys();let i=0;
    while i<h_count(keys){let key=h_at(keys,i);if j_get(config,key){h_setenv(key,j_s(config,key));}i=i+1;}
    h_setenv("FLEX_GUI_BACKEND","wayland");h_setenv("SDL_VIDEODRIVER",0);h_setenv("SDL_VIDEO_DRIVER",0);return config;
}
fn qy_proc(pid,file){return h_join(h_cat("/proc/",h_int(pid)),file);}
fn qy_rss(p){
    let mark=h_mark();let fd=syscall(2,qy_proc(load64(p),"statm"),0x80000,0,0,0,0);let amount=0;
    if fd>=0{
        let buf=h_take(256);let n=syscall(0,fd,buf,255,0,0,0);h_close(fd);
        if n>0{store8(buf+n,0);let fields=qa_words(buf);if h_count(fields)>=2{amount=h_number(h_at(fields,1))*4096;}}
    }
    h_reset(mark);return amount;
}
fn qy_fixed(n,scale){
    if n<0{return h_cat("-",qy_fixed(0-n,scale));}
    return h_cat3(h_int(n/scale),".",h_int(scale+n%scale)+1);
}
fn qy_seconds(row,key,ms){return j_set(row,key,j_node(6,qy_fixed(ms,1000)));}
fn qy_digit(s){
    let i=0;while load8(s+i)>=48 && load8(s+i)<=57{i=i+1;}
    if !i{return 0;}return h_number(h_slice(s,i));
}
fn qy_log(p,dir){
    h_save(h_join(dir,"stdout.log"),h_out(p));h_save(h_join(dir,"stderr.log"),h_err(p));
}

// Processes can disappear between a /proc listing and the read.
fn qy_read(path){
    let fd=syscall(2,path,0x80000,0,0,0,0);if fd<0{return "";}
    let buf=h_take(65537);let n=syscall(0,fd,buf,65536,0,0,0);h_close(fd);
    if n<=0{return "";}store8(buf+n,0);return buf;
}
fn qy_stat(pid){
    let s=qy_read(qy_proc(pid,"stat"));let i=h_len(s)-1;while i>=0 && load8(s+i)!=41{i=i-1;}
    if i<0{return "";}return s+i+2;
}
fn qy_children(pid,dest){
    let path=qy_proc(pid,h_cat3("task/",h_int(pid),"/children"));let list=qa_words(qy_read(path));let i=0;
    while i<h_count(list){let child=h_number(h_at(list,i));h_add(dest,child);qy_children(child,dest);i=i+1;}
    return dest;
}
fn qy_stopped(pids){
    let end=net_now()+3000;let alive=1;
    while alive{
        let mark=h_mark();alive=0;let i=0;
        while i<h_count(pids){
            let state=load8(qy_stat(h_at(pids,i)));if state && state!=90{alive=1;}i=i+1;
        }
        h_reset(mark);if alive{h_assert(net_now()<end,"Child processes survived cancellation");h_sleep(20);}
    }
}
