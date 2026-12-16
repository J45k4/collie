// Check GUI wakeups with an independent producer, real Escape input, and
// shutdown of the service belonging to this test's own Collie child.
import "lib/qa-wayland.flex";

fn ww_ns(){
    let t=h_take(16);h_assert(!syscall(228,1,t,0,0,0,0),"No monotonic clock");return load64(t)*1000000000+load64(t+8);
}
fn ww_pipes(binary){
    let input=h_take(8);let output=h_take(8);
    h_assert(!syscall(293,input,0x80800,0,0,0,0) && !syscall(293,output,0x80800,0,0,0,0),"Cannot create test pipes");
    let stage=qa_bin("stage");let report=qa_bin("report.json");if h_exists(stage){h_assert(!syscall(87,stage,0,0,0,0,0),"Stale stage file");}
    let env=h_env;h_setenv("WAYLAND_DEBUG","1");
    h_inherit_fd=load64(input)&0xffffffff;h_inherit_fd2=load64(output)>>32;
    let app=h_spawn(h_args(binary,h_int(h_inherit_fd),h_int(h_inherit_fd2),stage,report,0),"",0);
    h_close(h_inherit_fd);h_close(h_inherit_fd2);h_inherit_fd=-1;h_inherit_fd2=-1;h_env=env;
    let write=load64(input)>>32;let read=load64(output)&0xffffffff;let sent=0;let names=qa_words("read write gui hup");
    let i=0;while i<4{
        let name=h_at(names,i);let end=net_now()+6000;
        while !h_exists(stage) || !h_equal(h_read(stage),name){
            if h_pump(app,10) || net_now()>=end{wl_log("client",app);h_die(h_cat("Wait test failed before ",name));}
        }
        h_sleep(100);
        if !i{sent=ww_ns();h_assert(syscall(1,write,"R",1,0,0,0)==1,"Pipe producer failed");}
        if i==1{h_assert(syscall(0,read,h_take(8192),8192,0,0,0)>0,"No backpressure bytes");}
        if i==2{
            let args=h_args("wtype","-s","200","-k","Escape","-s");h_add(args,"50");
            wl_finish("wtype",h_spawn(args,"",0),3000,0);
        }
        if i==3{h_close(write);}i=i+1;
    }
    wl_finish("client",app,5000,0);h_close(read);
    let row=qa_load(report);let delay=j_n(row,"read_observed_ns")-sent;
    h_assert(qa_is(row,"backend","wayland") && j_n(row,"gui_key") && j_n(row,"write_backpressure") && j_n(row,"hangup") && j_n(row,"invalid"),"Missing joint-wait observation");
    h_assert(delay>=0 && delay<2500000000,"Missed read readiness");j_save(report,qa_num(row,"producer_to_observation_ns",delay));
    qa_pass("Pipe readiness, write backpressure, Escape input, hangup and invalid source");
}
fn ww_hidden(label,ms){
    let data=qa_dir(label);let args=h_args(wl_collie,"--hidden","--fixture",qa_fixture,"--data",data);
    qa_pair(args,"--run-ms",ms);qa_pair(args,"--dump-loop",qa_bin(h_cat(label,"-loop.json")));return args;
}
fn ww_service(pid){
    let ids=qa_words(qy_read(qy_proc(pid,h_cat3("task/",h_int(pid),"/children"))));
    let i=0;while i<h_count(ids){
        let child=h_number(h_at(ids,i));let buf=h_take(4097);let n=syscall(89,qy_proc(child,"exe"),buf,4096,0,0,0);
        if n>0 && n<4096{store8(buf+n,0);if h_equal(qy_base(buf),"service-native"){return child;}}i=i+1;
    }return 0;
}
fn ww_exit(){
    let app=h_spawn(ww_hidden("exit","10000"),"",0);let end=net_now()+5000;let service=0;
    while !service && net_now()<end && !h_pump(app,10){service=ww_service(load64(app));}
    h_assert(service,"Private service did not start");h_sleep(300);
    let fd=syscall(434,service,0,0,0,0,0);
    h_assert(fd>=0 && ww_service(load64(app))==service,"Private service already exited");
    let before=ww_ns();h_assert(!syscall(424,fd,15,0,0,0,0),"Cannot stop private service");h_close(fd);
    wl_finish("collie-exit",app,3000,1);
    j_save(qa_bin("exit-observation.json"),qa_num(qa_num(j_object(),"returncode",1),"signal_to_exit_ns",ww_ns()-before));
    qa_pass("Service termination wakes the GUI and returns failure");
}
fn ww_app(){
    wl_fixture("Deadline check","Keep the draft while visiting settings.",1);
    wl_run("collie-idle",ww_hidden("idle","1500"));let row=qa_load(qa_bin("idle-loop.json"));
    h_assert(qa_is(row,"backend","wayland") && j_n(row,"pidfd") && !j_n(row,"presents") && j_n(row,"iterations")<40 && !j_n(row,"zero_waits"),"Hidden client polled while idle");
    qa_pass("Hidden idle without frame-limited polling");
    let key=qa_opt("--settings-key","desktop-settings");
    h_assert(h_equal(key,"desktop-settings") || h_equal(key,"chat-menu"),"Unknown settings key");
    let args=wl_replay(wl_app("replay","--run-ms","2500"),key,350,500);wl_run("collie-replay",wl_events(args,"replay"));
    let state=qa_load(qa_bin("replay-state.json"));let loop=qa_load(qa_bin("replay-loop.json"));wl_native(qa_load(qa_bin("replay-window.json")));
    h_assert(qa_is(state,"page","chat") && qa_is(state,"draft","Häät 中文") && qa_is(state,"settings_section","account"),"Replay lost state");
    h_assert(j_n(loop,"source_wakes") && j_n(loop,"iterations")<100,"Unexpected service waits");
    qa_pass("Replay deadlines, Unicode draft, account settings and service wakeups");ww_exit();
}
fn main(argc,argv){
    wl_start(argc,argv,0,1);ww_pipes(h_real(wl_required("--binary")));if wl_collie{ww_app();}return 0;
}
