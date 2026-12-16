// Private null output shared by the offline desktop and media tests.
// Pulse clients are explicitly pointed at the socket inside the test directory.
import "../../desktop/container/image.flex";
import "qa.flex";
global qp_daemon=0;
global qp_name=0;
global qp_env=0;
fn qp_start(){
    let dir=qa_dir("pulse");let socket=h_join(dir,"native");qp_env=h_env;
    qp_name=h_cat("collie-audio-",qa_random(8));
    let args=h_args("podman","run","--rm","--pull=never","--network=none","--userns=keep-id");
    qa_pair(args,"--name",qp_name);
    qa_append(args,h_args("--cap-drop=ALL","--security-opt=no-new-privileges","--timeout=180","--log-driver=none","--volume",h_cat(dir,":/test:rw")));
    qa_append(args,h_args(box_image_name(),"pulseaudio","-n","--exit-idle-time=-1","--daemonize=no","--load=module-native-protocol-unix socket=/test/native auth-anonymous=true"));
    h_add(args,"--load=module-null-sink sink_name=test_output rate=48000 channels=2");
    qp_daemon=h_spawn(args,"",0);
    h_setenv("PULSE_SERVER",h_cat("unix:",socket));h_setenv("PULSE_SINK","test_output");h_setenv("PULSE_COOKIE",h_join(dir,"cookie"));
    let end=net_now()+8000;
    while net_now()<end{
        h_assert(!h_pump(qp_daemon,40),h_err(qp_daemon));
        if h_exists(socket){
            let test=h_run(h_args("pactl","list","short","sinks",0,0));
            if !h_status(test) && h_has(h_out(test),"test_output"){return 1;}
        }
    }
    h_die("Private audio server did not start");
}
fn qp_stop(){
    if qp_daemon{
        h_env=qp_env;h_run(h_args("podman","stop","-t","1",qp_name,0));
        qa_finish(qp_daemon);qp_daemon=0;
    }
}
fn qp_record(){
    h_assert(qp_daemon,"Private audio server is required");
    let args=h_args("parec","--raw","--device=test_output.monitor","--rate=48000","--channels=2","--format=s16le");
    h_add(args,"--latency-msec=40");h_add(args,qa_path("test.pcm"));return h_spawn(args,"",0);
}
fn qp_sample(p){let n=load8(p)+256*load8(p+1);if n>=32768{return n-65536;}return n;}
fn qp_check(listener){
    qa_finish(listener);qp_stop();let data=h_read(qa_path("test.pcm"));let size=h_file_size;
    let at=0;let heard=0;let window=24000*4;
    while at+window<size{
        let i=at;let crossings=0;
        while i<at+window-4{
            if qp_sample(data+i)<=0 && qp_sample(data+i+4)>0{crossings=crossings+1;}
            i=i+4;
        }
        if crossings>=218 && crossings<=222{heard=1;}at=at+window;
    }
    h_assert(heard,"Did not hear the browser's 440 Hz tone on the private output");
    at=size-window;while at<size{
        let x=qp_sample(data+at);h_assert(x>-10 && x<10,"Mute left audible output");at=at+4;
    }
    qa_pass("440 Hz browser audio and mute on an isolated sink");
}
