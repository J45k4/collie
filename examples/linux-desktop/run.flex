// Standalone, opt-in streamed desktop example. --smoke never opens a website.
import "../../desktop/container/image.flex";
import "record.flex";
global demo_image=0;
global demo_dir=0;
global demo_results=0;
global demo_control=0;
global demo_stream=0;
global demo_name=0;
global demo_device=0;
global demo_pub=0;
global demo_smoke=0;

fn demo_port(port){
    let result=h_trim(h_out(h_ok(h_args("podman","port",demo_name,h_cat(port,"/tcp"),0,0))));
    h_assert(h_starts(result,"127.0.0.1:") && !h_has(result,"\n"),"Demo ports must be bound to loopback");
    let n=h_number(result+10);h_assert(n>0 && n<=65535,"Invalid forwarded port");return n;
}
fn demo_start(){
    let box=qa_dir("box");let input=h_join(box,"input");
    h_compile(qa_cc,h_join(demo_dir,"input.flex"),input);
    let start=h_join(box,"start");qa_copy(qa_bin("container-start"),start);
    h_assert(syscall(90,start,448,0,0,0,0)==0,"Cannot make desktop init executable");
    demo_control=qa_random(16);demo_stream=qa_random(16);
    h_save(h_join(box,"control.key"),demo_control);h_save(h_join(box,"stream.key"),demo_stream);
    let args=h_args("podman","run","--name",demo_name,"--rm","--pull=never");
    qa_append(args,h_args("--userns=keep-id","--cap-drop=ALL","--cap-add=SYS_CHROOT","--security-opt=no-new-privileges","--network=pasta","--timeout=210"));
    qa_pair(args,"--publish","127.0.0.1::9095");qa_pair(args,"--publish","127.0.0.1::8554");
    qa_append(args,h_args("--memory=2g","--pids-limit=512","--shm-size=256m","--volume",h_cat(box,":/demo:ro"),demo_image));
    qa_append(args,h_args("dbus-run-session","--","/demo/start",0,0,0));
    demo_device=h_spawn(args,"",0);
    h_assert(qa_until(demo_device,"Private desktop ready",12000) && qa_until(demo_device,"Input device ready",5000),"Container did not start");
}
fn demo_publish(){
    let folder=qa_path("publisher");let cli=qa_bin("collie-stream");
    h_ok(h_args(cli,"init",folder,"127.0.0.1",h_int(qa_port()),0));
    let path=h_join(folder,"sources.json");let conf=qa_load(path);
    let src=c_json("{\"id\":\"linux\",\"label\":\"Debian Linux\",\"video\":\"rtsp-h264\"}");
    qa_str(src,"url",h_cat3("rtsp://127.0.0.1:",h_int(demo_port("8554")),h_cat("/",demo_stream)));
    j_set(conf,"sources",qa_one(src));j_save(path,conf);
    demo_pub=h_spawn(h_args(cli,"serve",folder,0,0,0),"",0);
    h_assert(qa_until(demo_pub,"Serving 127.0.0.1:",12000),"Cannot start the Collie stream publisher");
    return h_join(folder,"viewer.colliestream");
}
fn demo_log(child,name){
    let log=h_cat(h_out(child),h_err(child));
    h_save(h_join(demo_results,name),h_replace(h_replace(log,demo_control,"***"),demo_stream,"***"));
}
fn demo_task(profile,duration,record,instruction){
    qa_width=1200;qa_height=720;qa_events=j_array();qa_extra=h_vec();qa_fixture=qa_path("fixture.json");qa_data=qa_dir("chat");
    let saved=c_json("{\"navigation\":{\"page\":\"chat\"},\"permissions\":{\"network\":true,\"files_read\":true}}");
    qa_str(j_get(saved,"navigation"),"draft",instruction);qa_select("main");
    let session=qa_session("main",saved);let key=h_take(40);h_copy(key,demo_control,32);store64(key+32,demo_port("9095"));
    h_save_bytes(h_join(session,"files/desktop.key"),key,34,384);
    let source=h_read(h_join(demo_dir,"youtube.flex"));
    if demo_auth{source=h_replace(source,"global observe_dialog=0;","global observe_dialog=1;");}
    if demo_smoke{source=h_replace(source,"global verify_device_only=0;","global verify_device_only=1;");}
    let fixtures=qa_one(qa_done(qa_tool(source,"linux")));
    j_push(fixtures,qa_done(qa_message("The desktop script has finished. You can follow the live session in Streams.")));
    j_save(qa_fixture,fixtures);
    qa_click(90,"chat-apps","apps");qa_click(260,"app-open-streams","launch_app");
    qa_click_id(490,"media-video-1","media_video",1);qa_click(1900,"composer-send","send");
    qa_pair(qa_extra,"--stream-profile",profile);qa_pair(qa_extra,"--run-ms",h_int(duration));
    let args=qa_window();let env=h_env;qa_headless();let labels=0;
    h_timeout=duration+15000;
    if record{labels=demo_record(args,demo_device,duration);}else{h_add(args,"--hidden");h_ok(args);}
    h_env=env;qa_collect("collie");qa_png(h_join(demo_results,"collie.png"),qa_raw,qa_width,qa_height);
    h_assert(!h_has(j_dump(qa_state),demo_control) && !h_has(j_dump(qa_state),demo_stream),"Private credential leaked into UI state");
    h_assert(cj_int(qa_state,"media_video_live")==1,"No live desktop stream");
    let results=qa_result(j_need(qa_load(h_join(session,"session.json")),"messages"));
    let last=qa_last(results);let i=0;while i<j_count(results){qa_line(cj_text(j_at(results,i),"stdout"));i=i+1;}
    let marker="Verified the YouTube logo";if demo_smoke{marker="Verified the desktop pointer";}
    h_assert(j_n(last,"exit_code")==0 && qa_has(last,"stdout",marker),"Desktop task failed. Check collie.png");
    if demo_auth && qa_has(last,"stdout","Declined optional cookies"){h_assert(labels,"No confirmed dialog labels");}
    return labels;
}
fn demo_voice(){
    let args=h_args("podman","run","--pull=never","--rm","--network=none","--cap-drop=ALL");
    qa_append(args,h_args("--userns=keep-id","--security-opt=no-new-privileges",demo_image,"sh","-ec",
        "espeak-ng -v en-us -s 152 -w /tmp/voice.wav 'Open YouTube on the Linux desktop. Stay signed out.' && cat /tmp/voice.wav"));
    let p=h_ok(args);h_save_bytes(qa_path("voice.wav"),h_out(p),h_size(load64(p+16)),384);
}
fn demo_movie(instruction,labels){
    let movie=qa_path("desktop.mp4");let review=h_join(demo_results,"astra.json");
    if demo_auth{
        let args=h_args("ffmpeg","-v","error","-y","-i",movie);
        qa_pair(args,"-i",qa_path("voice.wav"));qa_append(args,h_args("-af","apad","-c:v","copy","-c:a","aac"));
        movie=qa_path("collie.mp4");qa_append(args,h_args("-b:a","96k","-shortest","-movflags","+faststart",movie));h_ok(args);
    }
    syscall(87,review,0,0,0,0,0);let output=h_join(demo_results,"collie.mp4");qa_copy(movie,output);
    qa_line(h_cat("Recording saved to ",output));
    if demo_auth{
        let report=demo_inspect(movie);qa_str(report,"instruction",instruction);
        if labels{qa_str(report,"dialog_labels",labels);}else{j_set(report,"dialog_labels",cj_null());}
        qa_str(report,"control","Scripted Flexscript in the Collie VM");qa_str(report,"audio","Synthetic speech, no microphone");
        qa_str(report,"recording_sha256",h_sha(movie));j_save(review,report);
    }
}
fn main(argc,argv){
    qa_begin(argc,argv);syscall(95,63,0,0,0,0,0);
    demo_image=box_image_name();demo_dir="examples/linux-desktop";
    if qa_arg("--help"){return qa_line("collie-linux-demo [--build] [--record] [--astra | --smoke] [--seconds 15..75] [--out PACKAGE] [--results DIR]");}
    demo_smoke=qa_arg("--smoke");let record=qa_arg("--record") || qa_arg("--astra");
    let duration=demo_ms(qa_opt("--seconds","18"));
    h_assert(duration>=15000 && duration<=75000 && (!qa_arg("--astra") || (duration==18000 && !demo_smoke)),"Use 15 to 75 seconds, or 18 seconds with --astra");
    if demo_smoke{duration=6500;}
    h_assert(h_equal(h_trim(h_out(h_ok(h_args("podman","info","--format","{{.Host.Security.Rootless}}",0,0)))),"true"),"Use rootless Podman");
    demo_results=h_absolute(qa_opt("--results","build/streams/linux-demo"));h_mkdir(demo_results);
    if qa_arg("--build"){
        h_timeout=900000;let build=h_args("podman","build","-t",demo_image,"-f",h_join(demo_dir,"Containerfile"));
        h_add(build,demo_dir);h_ok(build);h_timeout=30000;
    }
    let instruction="Open YouTube on the Linux desktop. Stay signed out.";
    if demo_smoke{instruction="Verify the desktop stream and move the mouse.";}
    if qa_arg("--astra"){
        let home=h_getenv("CODEX_HOME");if !home{home=h_join(h_getenv("HOME"),".codex");}
        demo_auth=h_join(home,"auth.json");h_assert(h_exists(demo_auth),"Sign in with Codex before using --astra");
        demo_voice();instruction=demo_listen();duration=47000;
    }
    // Own the container outside the task so errors also stop the disposable session.
    demo_name=h_cat("collie-desktop-",qa_random(10));let child=syscall(57,0,0,0,0,0,0);h_assert(child>=0,"Cannot start demo task");
    if child{
        let code=qa_status(child);h_run(h_args("podman","stop","-t","1",demo_name,0));
        if code{return code;}
        let labels=0;if h_exists(qa_path("labels")){labels=h_read(qa_path("labels"));}
        if record{demo_movie(instruction,labels);}return 0;
    }
    syscall(157,1,9,0,0,0,0);demo_start();let profile=demo_publish();
    qa_line("Connected disposable desktop to Collie");demo_task(profile,duration,record,instruction);
    qa_finish(demo_pub);demo_log(demo_pub,"publisher.log");
    h_run(h_args("podman","stop","-t","1",demo_name,0));qa_finish(demo_device);
    demo_log(demo_device,"device.log");return 0;
}
