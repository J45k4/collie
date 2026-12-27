// Run from the repository root. The model only sees the private X display.
// The init override and Podman mounts are local to this service process.
import "../../scripts/lib/qa-host.flex";
import "../../desktop/container/frame.flex";
import "../../lib/safe-json.flex";

fn demo_bundle(){
    let exe=h_real(h_executable(qa_opt("--blender","blender")));let dir=h_dir(exe);
    h_assert(qa_suffix(exe,"/blender") && h_isdir(h_join(dir,"lib")) &&
        h_exists(h_join(dir,"blender-launcher")) && h_exists(h_join(dir,"blender.desktop")),
        "Supply --blender /path/to/blender from an unpacked Linux Blender distribution");
    return dir;
}
fn demo_mount(path,spec){
    h_assert(!h_has(path,":") && !h_has(path,",") && !h_has(path,"$") &&
        !h_has(path,"\n") && !h_has(path,"\r"),"Unsupported mount path");
    return j_dump(j_string(h_cat(path,spec)));
}
fn demo_service(bundle,work,fd){
    // Put the example's init beside private links to the unmodified package.
    let bin=qa_dir("bin");let names=h_args("engine","ui-host","broker.so","container-device",0,0);
    let i=0;while i<h_count(names){
        let name=h_at(names,i);i=i+1;
        h_assert(syscall(88,h_real(qa_bin(name)),h_join(bin,name),0,0,0,0)==0,"Cannot link the Collie runtime");
    }
    h_compile(qa_cc,"examples/blender-workspace/desktop.flex",h_join(bin,"container-start"));
    let cfg=qa_path("containers.conf");
    let volumes=h_cat3(demo_mount(bundle,":/opt/blender:ro"),",",demo_mount(work,":/output:rw"));
    h_save(cfg,h_cat3("[containers]\nvolumes = [",volumes,"]\n"));
    let opts=h_args("--box-fd",h_int(fd),"--engine",h_join(bin,"engine"),0,0);
    let env=h_env;h_setenv("CONTAINERS_CONF_OVERRIDE",cfg);
    h_inherit_fd=fd;qh_open(qa_dir("profile"),opts);h_close(fd);h_inherit_fd=-1;h_env=env;
    qh_permission("workers",1);qh_action("box_start");qh_limit(30000);
    while !cj_int(qh_view,"box_running"){
        qh_poll();qh_quiet();let error=cj_text(qh_view,"box_error");h_assert(!h_len(error),error);
    }
}
// Read one bounded, regular file. In particular, never follow a link placed in
// the private output directory by the guest. The caller owns the destination.
fn demo_copy(src,dest){
    let fd=syscall(2,src,0xa0800,0,0,0,0);let st=h_take(144); // CLOEXEC | NOFOLLOW | NONBLOCK
    h_assert(fd>=0 && !syscall(5,fd,st,0,0,0,0) && (load64(st+24)&0xf000)==0x8000,"Expected a regular Blender file");
    let bytes=load64(st+48);h_assert(bytes>0 && bytes<=67108864,"This example accepts scenes up to 64 MiB");
    let data=h_take(bytes);
    h_assert(qa_read_n(fd,data,bytes)==bytes,"Cannot read the complete scene");h_close(fd);
    h_save_bytes(dest,data,bytes,384);return h_sha_bytes(data,bytes);
}
fn demo_video(out){
    if !qa_arg("--record"){return 0;}
    let args=h_args("ffmpeg","-v","error","-nostdin","-f","rawvideo");
    qa_append(args,h_args("-pixel_format","rgba","-video_size","960x540","-framerate","10"));
    qa_append(args,h_args("-i","pipe:0","-c:v","libx264","-threads","3"));
    qa_append(args,h_args("-crf","15","-pix_fmt","yuv420p","-movflags","+faststart"));
    h_add(args,h_join(out,"action.mp4"));return h_spawn(args,0,0);
}
fn demo_frames(display,video,next){
    let n=load64(display);if !n || n==load64(display+8){return next;}
    if video{
        let now=net_now();
        while next<=now{qa_write(video,box_pixels(display,n),2073600);next=next+100;}
    }
    store64(display+8,n);return next;
}

// Let Astra translate a goal into a single scoped visual task. There is no
// fallback to coordinates, scripted keys or a host command if it gets stuck.
fn demo_turn(goal,display,video,out){
    let start=net_now();let next=start;let previous="";let seen=0;let denied=0;
    if goal{
        let prefix="Use delegate(\"visual\",\"desktop\",goal) once, print only its normal report from the program, then summarize. Pass on the full goal, including any literal strings. If blocked, stop. Goal: Open the private copy Model.blend using the visible Open Blender button. Dismiss the startup panel if needed. ";
        let suffix=" Save this edit via File > Save to the same disposable Model.blend, verify the result and stop. No scripts, other files or other apps.";
        qh_text("submit","text",h_cat3(prefix,goal,suffix));
    }
    qh_limit(390000);
    while (!goal && net_now()-start<2000) || (goal && (!seen || qh_busy())){
        let first=j_count(qh_packets);qh_poll();qh_quiet();
        while first<j_count(qh_packets){
            if cj_int(cj_get(j_at(qh_packets,first),"data"),"busy"){seen=1;}
            first=first+1;
        }
        let status=cj_text(qh_view,"status");
        if !h_equal(previous,status) && h_len(status){qa_line(status);previous=status;}
        if !denied && h_len(cj_text(qh_field("permission_request"),"key")){
            denied=1;qh_action("cancel");qa_line("Stopped on an unexpected permission request.");
        }
        next=demo_frames(display,video,next);h_sleep(25);
    }
    h_assert(load64(display)>0,"No screen frames from Collie");
    if !goal{return 1;}
    let results=qa_result(j_need(qh_saved(),"messages"));
    let report=j_object();qa_num(report,"elapsed_ms",net_now()-start);
    j_set(report,"results",results);j_save(h_join(out,"report.json"),report);
    if denied || j_count(results)!=1{return 0;}
    let result=j_at(results,0);let worker=sj_parse(h_trim(cj_text(result,"stdout")));
    if !worker || !qa_is(worker,"role","visual") || !qa_is(worker,"target","desktop"){return 0;}
    qa_line(cj_text(worker,"report"));
    return qa_is(worker,"status","done") && qa_is(result,"state","continue") && j_count(cj_array(result,"views"))==1;
}

// Check both before using the model and immediately before the handoff.
fn demo_vacant(ws){
    let spaces=sj_parse(h_out(h_ok(h_args("hyprctl","-j","workspaces",0,0,0))));
    h_assert(spaces && j_kind(spaces)==3 && j_count(spaces)>0,"Cannot check Hyprland workspaces");
    let i=0;while i<j_count(spaces){
        h_assert(cj_int(j_at(spaces,i),"id")!=ws,"Workspace already exists. Choose an unused number.");
        i=i+1;
    }
    return 0;
}
fn demo_mapped(scene,ws){
    let clients=sj_parse(h_out(h_ok(h_args("hyprctl","-j","clients",0,0,0))));
    h_assert(clients && j_kind(clients)==3,"Cannot inspect Blender windows");
    let home=h_getenv("HOME");let short=scene;
    if home && h_starts(scene,h_cat(home,"/")){short=h_cat("~",scene+h_len(home));}
    let i=0;while i<j_count(clients){
        let win=j_at(clients,i);i=i+1;
        if cj_int(win,"mapped") && cj_int(cj_get(win,"workspace"),"id")==ws &&
            (qa_is(win,"class","blender") || qa_is(win,"class","Blender")) &&
            (qa_has(win,"title",scene) || qa_has(win,"title",short)){return 1;}
    }
    return 0;
}
// Both paths come from the host. No goal or worker text enters the command.
fn demo_show(bundle,scene,ws){
    demo_vacant(ws);
    h_assert(!h_has(bundle,"'") && !h_has(scene,"'") && !h_has(scene,"\n") && !h_has(scene,"\r"),"Cannot quote launch paths");
    let cmd=h_cat3("exec '",bundle,"/blender' --disable-autoexec --window-maximized '");
    let expr=h_cat3("hl.dsp.exec_cmd(",j_dump(j_string(h_cat3(cmd,scene,"'"))),", { workspace = \"");
    expr=h_cat3(expr,h_int(ws)," silent\", no_initial_focus = true })");
    let reply=h_ok(h_args("hyprctl","dispatch",expr,0,0,0));
    h_assert(h_equal(h_trim(h_out(reply)),"ok"),"Hyprland did not accept the launch");
    let end=net_now()+15000;
    while !demo_mapped(scene,ws){
        h_assert(net_now()<end,"Saved the scene, but could not verify the Blender window on that workspace.");
        h_sleep(350);
    }
    qa_line(h_cat("Blender is open on workspace ",h_int(ws)));
}
fn main(argc,argv){
    qa_begin(argc,argv);h_timeout=420000;
    let src=qa_opt("--scene","");let goal=qa_opt("--goal",0);let out=qa_opt("--output","");
    let ws=h_number(qa_opt("--workspace","0"));
    h_assert(!qa_arg("--workspace") || (ws>0 && ws<=2147483647),"Expected a positive workspace number");
    h_assert(h_len(out) && qa_suffix(src,".blend") && ((goal && h_len(h_trim(goal)) && !qa_arg("--smoke")) || (!goal && qa_arg("--smoke") && !ws)),
        "Use --blender PATH --scene FILE.blend --output NEW_DIR (--smoke | --goal TEXT [--workspace NUMBER]) [--record]");
    if ws{demo_vacant(ws);}
    let bundle=demo_bundle();let work=h_real(qa_dir("work"));let model=h_join(work,"Model.blend");
    let digest=demo_copy(h_real(src),model);
    h_assert(syscall(83,out,448,0,0,0,0)==0,"Choose a new --output directory under an existing parent");
    out=h_real(out);
    let fd=box_buffer(BOX_VIDEO_BYTES);h_assert(fd>2,"No display fd");
    let display=box_map(fd,BOX_VIDEO_BYTES);h_assert(display,"No display mapping");
    demo_service(bundle,work,fd);qa_line("Connected to the private Collie desktop");
    let video=demo_video(out);let ok=demo_turn(goal,display,video,out);
    qh_action("box_stop");qh_close();
    if video{qa_eof(video);h_check(qa_wait(video,15000),0,0);}
    h_assert(ok,"No successful visual report. Inspect report.json before retrying.");
    if !goal{qa_line("Display check passed. No model was called.");return 0;}
    let saved=h_join(out,"Model.blend");let changed=demo_copy(model,saved);
    h_assert(!h_equal(digest,changed),"The worker did not save a changed scene.");
    qa_line(h_cat("Saved ",saved));
    if ws{demo_show(bundle,saved,ws);}
    return 0;
}
