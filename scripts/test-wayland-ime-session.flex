// Disposable headless Sway and D-Bus. A parent owns each long-lived process
// so failures in a fixture still stop the keyboard, compositor and bus.
import "lib/qa-wayland.flex";

global ws_self=0;
global ws_display=0;
global ws_session=0;
global ws_scale=0;
global ws_swaymsg=0;
global ws_runtime=0;
global ws_bench=0;
fn ws_tool(name){return h_join(h_dir(ws_self),name);}
fn ws_exec(args,log){
    let out=syscall(2,log,0x80241,384,0,0,0);h_assert(out>=0,"Cannot open session log");
    h_assert(syscall(33,out,1,0,0,0,0)==1 && syscall(33,out,2,0,0,0,0)==2,"Cannot redirect session log");
    h_close_inherited();h_restore_sigpipe();store64(args+8+8*h_count(args),0);
    syscall(59,h_executable(h_at(args,0)),args+8,h_env,0,0,0);h_die("Cannot launch private session component");
}
fn ws_start_input(){
    let out=h_getenv("COLLIE_IME_ARTIFACTS");let keys=qy_keys();let obj=j_object();let i=0;
    while i<h_count(keys){let key=h_at(keys,i);let value=h_getenv(key);if value{qa_str(obj,key,value);}i=i+1;}
    let runtime=j_s(obj,"XDG_RUNTIME_DIR");
    h_assert(h_starts(runtime,"/tmp/fs-ime-") && h_len(j_s(obj,"WAYLAND_DISPLAY")) && h_len(j_s(obj,"DBUS_SESSION_BUS_ADDRESS")),"Not a private session");
    let temp=h_join(out,"session.part");j_save(temp,obj);
    h_assert(!syscall(82,temp,h_join(out,"session.json"),0,0,0,0),"Cannot publish temporary session");
    let args=h_args("fcitx5","-D","--disable","all","--enable","wayland,waylandim,dbus,dbusfrontend,keyboard,pinyin,punctuation,classicui");
    qa_pair(args,"--verbose","key_trace=5");ws_exec(args,h_join(out,"fcitx.log"));
}
fn ws_mounts(){
    let list=qa_lines(h_read("/proc/self/mountinfo"));let matches=j_array();let i=0;let prefix=h_cat(ws_runtime,"/");
    while i<h_count(list){
        let line=h_at(list,i);
        if h_has(line,prefix){
            let f=qa_words(line);let path=h_at(f,4);let off=h_find(line," - ");
            if h_starts(path,prefix) && off>=0{let kind=h_at(qa_words(line+off+3),0);j_push(matches,j_push(qa_one(j_string(path)),j_string(kind)));}
        }i=i+1;
    }return matches;
}
fn ws_cleanup(){
    let mounts=ws_mounts();let audit=j_set(j_object(),"initial",mounts);let unmounted=j_array();let end=net_now()+3000;
    while j_count(mounts) && net_now()<end{h_sleep(60);mounts=ws_mounts();}
    let i=0;while i<j_count(mounts){
        let item=j_at(mounts,i);let path=j_value(j_at(item,0));let kind=j_value(j_at(item,1));
        h_assert(h_equal(path,h_join(ws_runtime,"doc")) && h_equal(kind,"fuse.portal"),"Unexpected mount under test runtime, leaving it untouched");
        let p=h_run(h_args("fusermount3","-u",path,0,0,0));let row=qa_str(j_object(),"path",path);
        qa_str(row,"stderr",h_err(p));qa_num(row,"returncode",h_status(p));j_push(unmounted,row);i=i+1;
    }
    let remaining=ws_mounts();j_set(audit,"unmounted",unmounted);j_set(audit,"remaining",remaining);
    j_save(qa_bin("runtime-cleanup.json"),audit);h_assert(!j_count(remaining),"Private runtime still mounted");
    h_remove(ws_runtime);
}
fn ws_end(p){
    if h_status(p)==-999 && !h_pump(p,0){
        syscall(62,-load64(p),15,0,0,0,0);let end=net_now()+5000;
        while net_now()<end && !h_pump(p,25){}
        if h_status(p)==-999{h_stop(p);}
    }
}
fn ws_call(args,seconds){
    let timeout=h_timeout;h_timeout=seconds*1000;let p=h_spawn(args,"",0);let deadline=net_now()+h_timeout;
    while !h_pump(p,150){if net_now()>=deadline{h_stop(p);h_die(h_cat("Test timed out ",h_at(args,0)));}}
    h_wait(p);h_timeout=timeout;
    h_print(1,h_out(p));h_check(p,0,0);return p;
}
fn ws_args(tool,out){return h_args(ws_tool(tool),"--session",ws_session,"--out",qa_bin(out),0);}
fn ws_app(args){if wl_collie{qa_pair(args,"--collie",wl_collie);}return args;}
fn ws_file(key){return h_real(wl_required(key));}
fn ws_names(key){
    let list=h_vec();let i=qa_arg(key);if !i{return list;}i=i+1;
    while i<qa_argc && !h_starts(load64(qa_argv+i*8),"--"){h_add(list,load64(qa_argv+i*8));i=i+1;}
    h_assert(h_count(list)>0,h_cat("Missing values for ",key));return list;
}
fn ws_suite(name,args){
    if !args{args=h_vec();}
    // Each run has its own output so scheduled, typing and query modes
    // cannot overwrite the ordinary correctness evidence.
    let run=ws_args("test-presentation-pair",h_cat(name,"-smoke"));qa_pair(run,"--benchmark",ws_bench);
    ws_call(qa_append(run,args),250);
    if !h_equal(name,"paired") || qa_arg("--paired-performance"){
        run=h_args(ws_tool("benchmark-ui"),"--baseline",ws_bench,"--candidate",ws_bench,"--presentation-feedback");
        qa_pair(run,"--out",qa_bin(h_cat(name,"-performance")));ws_call(qa_append(run,args),1500);
    }
}
fn ws_pair(){
    ws_suite("paired",0);
    if qa_arg("--native-submit-control"){
        let args=ws_args("compare-native-submission","native-submission-control");
        qa_pair(args,"--before",ws_file("--native-submit-control"));qa_pair(args,"--after",ws_bench);
        if qa_arg("--native-control-contexts"){h_add(args,"--context-versions");qa_append(args,ws_names("--native-control-contexts"));}
        if qa_arg("--native-control-scenes"){h_add(args,"--scenes");qa_append(args,ws_names("--native-control-scenes"));}
        if qa_arg("--native-measure-reuse-control"){h_add(args,"--measure-reuse-control");}
        if qa_arg("--native-direct-copy-control"){h_add(args,"--direct-copy-control");}
        ws_call(args,1500);
    }
    if qa_arg("--paired-typing"){ws_suite("typing",qa_words("--scenes typing"));}
    let arrival=qa_opt("--paired-arrival-ms","0");
    if h_number(arrival){
        let args=qa_words("--scenes scroll selection typing");qa_pair(args,"--replay-interval-ms",arrival);ws_suite("arrival",args);
    }
    if qa_arg("--paired-gpu") || qa_arg("--paired-gpu-present"){
        let args=qa_words("--scenes scroll selection stream navigation typing --replay-interval-ms 23");
        if qa_arg("--paired-gpu-present"){h_add(args,"--gpu-present-timing");}else{h_add(args,"--gpu-timing");}ws_suite("gpu",args);
    }
}
fn ws_other(name){
    let key=h_cat3("--",name,"-fixture");if !qa_arg(key){return 0;}
    let args=ws_args("test-wayland-fixtures",name);qa_pair(args,"--kind",name);qa_pair(args,"--swaymsg",ws_swaymsg);
    let i=1;while i<qa_argc{
        if h_equal(load64(qa_argv+i*8),key){
            i=i+1;h_assert(i<qa_argc,h_cat("Missing executable for ",key));qa_pair(args,"--binary",h_real(load64(qa_argv+i*8)));
        }i=i+1;
    }
    ws_call(args,420);
}
fn ws_optional(){
    if qa_arg("--typing-protocol-trace"){
        ws_call(qa_pair(ws_args("test-typing-protocol","typing-protocol"),"--benchmark",ws_file("--typing-protocol-trace")),120);
    }
    ws_other("model-copy");ws_other("measure-reuse");ws_other("canvas-clear");ws_other("egl-config");ws_other("font-sizing");
    if qa_arg("--idle-focus"){
        let seconds=qa_opt("--idle-seconds","60");let runs=qa_opt("--idle-runs","1");
        let args=ws_app(ws_args("test-collie-idle","idle"));qa_pair(args,"--focus",ws_file("--idle-focus"));
        qa_pair(args,"--seconds",seconds);qa_pair(args,"--runs",runs);qa_pair(args,"--swaymsg",ws_swaymsg);
        ws_call(args,(h_number(seconds)+20)*4*h_number(runs)+60);
    }
    if qa_arg("--text-fixture"){
        let args=h_args(ws_file("--text-fixture"),"--native",qa_bin("results/text-editing-"),0,0,0);
        let facts=c_json(h_out(wl_run("results/text-editing",args)));
        h_assert(qa_is(facts,"backend","wayland") && j_n(facts,"scale")==ws_scale && !j_n(facts,"gl_error"),"Native text fixture failed");
        wl_capture(qa_bin("results/text-editing-capture"),j_n(facts,"width"),j_n(facts,"height"));qa_pass("Native retained Unicode editor");
    }
    if qa_arg("--chat-switch-check"){
        let tool=ws_file("--chat-switch-check");let args=h_args(tool,ws_session,0,0,0,0);
        if h_equal(qy_base(tool),"test-collie-chat-switch") && wl_collie{
            args=h_args(tool,"--session",ws_session,"--package",h_dir(wl_collie),0);qa_pair(args,"--out",qa_bin("chat-switch"));
        }
        let p=ws_call(args,90);wl_log("chat-switch",p);
    }
    if qa_arg("--weighted-fixture"){
        wl_run("results/weighted-layout",h_args(ws_file("--weighted-fixture"),0,0,0,0,0));qa_pass("Weighted layout on a native window");
    }
    ws_other("gpu-timing");ws_other("renderer-state");ws_other("window");
    if ws_bench{ws_pair();}ws_other("sdl-presentation");ws_other("presentation");
    if qa_arg("--wait-fixture"){
        let args=ws_app(ws_args("test-wayland-wait","wait"));qa_pair(args,"--binary",ws_file("--wait-fixture"));
        if 1600000/ws_scale<960{qa_pair(args,"--settings-key","chat-menu");}ws_call(args,90);
    }
    if qa_arg("--benchmark"){
        let args=ws_app(ws_args("test-wayland-ui","ui-smoke"));qa_pair(args,"--benchmark",ws_file("--benchmark"));
        if qa_arg("--benchmark-feedback"){h_add(args,"--native-feedback");}ws_call(args,150);
    }
}
fn ws_fork(){
    let pid=syscall(57,0,0,0,0,0,0);h_assert(pid>=0,"Cannot start test child");
    if !pid{syscall(157,1,9,0,0,0,0);}return pid;
}
fn ws_tests(){
    let end=net_now()+10000;
    while !h_exists(ws_session) && net_now()<end{h_sleep(20);}
    h_assert(h_exists(ws_session),"Private compositor failed to start, inspect sway.log");
    let session=qy_session(ws_session,1);h_assert(h_equal(j_s(session,"XDG_RUNTIME_DIR"),ws_runtime),"Unexpected session runtime");
    end=net_now()+5000;let ready=0;
    while !ready && net_now()<end{
        let p=h_run(h_args("fcitx5-remote","-n",0,0,0,0));
        wl_log("probe",p);
        if !h_status(p){ready=1;}else{h_sleep(75);}
    }
    h_assert(ready,"Private Fcitx failed to start, inspect fcitx.log");
    let args=ws_app(ws_args("test-wayland-ime","results"));qa_pair(args,"--binary",ws_file("--binary"));qa_pair(args,"--expect-scale",h_int(ws_scale));
    ws_call(args,90);
    if !ws_bench && !qa_arg("--typing-protocol-trace") && !qa_arg("--chat-switch-check"){ws_optional();return 0;}
    // Both SDL and native clients must see the same keyboard and focus.
    let keyboard=h_spawn(h_args("wtype","-s","3600000",0,0,0),"",0);
    h_sleep(150);h_assert(!h_pump(keyboard,0),"Persistent virtual keyboard failed");
    let worker=ws_fork();
    if !worker{
        let devices=c_json(h_out(h_check(h_run(h_args(ws_swaymsg,"-r","-t","get_inputs",0,0)),0,0)));
        h_assert(qa_find(devices,"type","keyboard"),"No private keyboard");
        j_save(qa_bin("keyboard.json"),j_set(qa_num(j_object(),"pid",load64(keyboard)),"devices",devices));
        ws_optional();syscall(231,0,0,0,0,0,0);
    }
    let status=qa_status(worker);ws_end(keyboard);h_save(qa_bin("keyboard.log"),h_cat(h_out(keyboard),h_err(keyboard)));
    let audit=qa_num(j_object(),"pid",load64(keyboard));qa_flag(audit,"stopped",h_status(keyboard)!=-999);
    j_save(qa_bin("keyboard-cleanup.json"),qa_num(audit,"returncode",h_status(keyboard)));return status;
}
fn ws_prepare(){
    let desktop=h_getenv("XDG_RUNTIME_DIR");if !desktop{desktop=h_cat("/run/user/",h_int(syscall(102,0,0,0,0,0,0)));}
    h_setenv("FLEX_IME_DESKTOP_RUNTIME",desktop);
    let list=qa_words("DISPLAY WAYLAND_DISPLAY SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS DBUS_SESSION_BUS_PID DBUS_SESSION_BUS_WINDOWID SESSION_MANAGER WAYLAND_DEBUG");
    let i=0;while i<h_count(list){h_setenv(h_at(list,i),0);i=i+1;}
    // SDL and the native client must use the same logical viewport at
    // fractional scales. Keep the requested output scale for both.
    wl_auto();h_setenv("SDL_VIDEO_WAYLAND_SCALE_TO_DISPLAY","0");h_setenv("XDG_CONFIG_HOME",qa_bin("config"));h_setenv("XDG_DATA_HOME",qa_bin("data"));
    h_setenv("XDG_STATE_HOME",qa_bin("state"));h_setenv("XDG_CACHE_HOME",qa_bin("cache"));
    h_mkdir(qa_bin("config/fcitx5"));h_mkdir(qa_bin("data"));h_mkdir(qa_bin("state"));h_mkdir(qa_bin("cache"));
    h_setenv("WLR_BACKENDS","headless");h_setenv("WLR_LIBINPUT_NO_DEVICES","1");h_setenv("WLR_RENDERER","gles2");
    h_setenv("WLR_RENDER_DRM_DEVICE",h_real(qa_opt("--render-node","/dev/dri/renderD128")));h_setenv("XDG_CURRENT_DESKTOP","sway");
    let bin="/usr/bin";
    if qa_arg("--package-root"){
        let usr=h_join(ws_file("--package-root"),"usr");bin=h_join(usr,"bin");
        h_setenv("LD_LIBRARY_PATH",h_join(usr,"lib"));h_setenv("XDG_DATA_DIRS",h_join(usr,"share:/usr/share"));
        h_setenv("FCITX_ADDON_DIRS",h_join(usr,"lib/fcitx5:/usr/lib/fcitx5"));h_setenv("FCITX_DATA_DIRS",h_join(usr,"share/fcitx5:/usr/share/fcitx5"));
        h_setenv("LIBIME_MODEL_DIRS",h_join(usr,"share/libime"));
    }
    ws_swaymsg=h_join(bin,"swaymsg");ws_display=h_real(qa_opt("--sway",h_join(bin,"sway")));
    h_save(qa_bin("config/fcitx5/profile"),"[Groups/0]\nName=Default\nDefault Layout=us\nDefaultIM=pinyin\n\n[Groups/0/Items/0]\nName=keyboard-us\nLayout=\n\n[Groups/0/Items/1]\nName=pinyin\nLayout=\n\n[GroupOrder]\n0=Default\n");
    ws_session=qa_bin("session.json");if h_exists(ws_session){h_assert(!syscall(87,ws_session,0,0,0,0,0),"Cannot clear old session");}
    h_setenv("COLLIE_IME_ARTIFACTS",qa_out);ws_runtime=h_cat("/tmp/fs-ime-",qa_random(12));
    h_assert(!syscall(83,ws_runtime,448,0,0,0,0),"Cannot allocate private compositor runtime");h_setenv("XDG_RUNTIME_DIR",ws_runtime);
    // Only the random private path goes into the compositor command.
    let helper=h_join(ws_runtime,"start-input");h_assert(!syscall(88,ws_self,helper,0,0,0,0),"Cannot link private input helper");
    let config=h_cat3("xwayland disable\noutput HEADLESS-1 mode 1600x1000@60Hz scale ",qy_fixed(ws_scale,1000),"\nseat seat0 fallback true\ninput * xkb_layout us\ndefault_border none\ngaps inner 0\ngaps outer 0\nfocus_follows_mouse no\nexec ");
    h_save(qa_bin("sway.conf"),h_cat3(config,helper," --start-ime\n"));
}
fn ws_check(){
    wl_required("--binary");ws_scale=h_number(qa_opt("--scale","1250"));let arrival=h_number(qa_opt("--paired-arrival-ms","0"));
    h_assert(ws_scale>=1000 && ws_scale<=4000 && arrival>=0 && arrival<=1000,"Invalid scale or replay interval");
    if qa_arg("--collie"){wl_collie=ws_file("--collie");}
    if qa_arg("--paired-benchmark"){ws_bench=ws_file("--paired-benchmark");}
    if arrival || qa_arg("--paired-typing") || qa_arg("--paired-performance") || qa_arg("--paired-gpu") || qa_arg("--paired-gpu-present") || qa_arg("--native-submit-control"){
        h_assert(ws_bench,"Paired modes need --paired-benchmark");
    }
    if qa_arg("--native-control-contexts") || qa_arg("--native-control-scenes") || qa_arg("--native-direct-copy-control") || qa_arg("--native-measure-reuse-control"){
        h_assert(qa_arg("--native-submit-control"),"Missing --native-submit-control");
    }
    if qa_arg("--idle-focus"){
        let seconds=h_number(qa_opt("--idle-seconds","60"));let runs=h_number(qa_opt("--idle-runs","1"));
        h_assert(wl_collie && seconds>=2 && seconds<=600 && runs>=1 && runs<=7,"Idle tests need Collie, 2..600 seconds and 1..7 runs");
    }
}
fn main(argc,argv){
    h_environment(argc,argv);
    if argc==2 && h_equal(load64(argv+8),"--start-ime"){ws_start_input();}
    if argc==2 && h_equal(load64(argv+8),"--start-sway"){
        let out=h_getenv("COLLIE_IME_ARTIFACTS");let args=h_args("dbus-run-session","--",h_getenv("COLLIE_IME_SWAY"),"--unsupported-gpu","--config",h_join(out,"sway.conf"));
        h_add(args,"--debug");ws_exec(args,h_join(out,"sway.log"));
    }
    qa_begin(argc,argv);ws_self=h_real(load64(argv));ws_check();
    qa_out=h_absolute(qa_opt("--out","build/migration/ime-headless-tests"));h_mkdir(qa_out);ws_prepare();
    h_setenv("COLLIE_IME_SWAY",ws_display);
    let sway=h_spawn(h_args(ws_self,"--start-sway",0,0,0,0),"",0);
    let worker=ws_fork();if !worker{return ws_tests();}
    let status=qa_status(worker);ws_end(sway);h_print(2,h_err(sway));ws_cleanup();qa_line(h_cat("Stopped private compositor for ",qa_out));return status;
}
