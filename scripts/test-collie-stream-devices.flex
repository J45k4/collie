// Real capture and playback on isolated PipeWire, PulseAudio and portal services.
import "lib/qa-streams.flex";
global sd_children=0;
global sd_portal=0;
global sd_node=0;
global sd_dir=0;
global sd_profile=0;
fn sd_launch(args){
    let p=h_spawn(args,"",0);h_add(sd_children,p);return p;
}
fn sd_poll(args,contains){
    let end=net_now()+10000;
    while net_now()<end{
        let mark=h_mark();let p=h_run(args);
        if !h_status(p) && h_has(h_out(p),contains){return 1;}
        h_reset(mark);h_sleep(40);
    }
    h_die(h_cat("Timeout waiting for ",contains));
}
fn sd_setup(){
    qa_headless();qa_profile(qa_work);sd_children=h_vec();
    let bus=h_cat("unix:path=",qa_path("bus"));
    h_setenv("XDG_RUNTIME_DIR",qa_work);h_setenv("XDG_STATE_HOME",qa_work);
    h_setenv("PIPEWIRE_RUNTIME_DIR",qa_work);h_setenv("PIPEWIRE_REMOTE","pipewire-0");
    h_setenv("PULSE_SERVER",h_cat("unix:",qa_path("pulse/native")));
    h_setenv("DBUS_SESSION_BUS_ADDRESS",bus);h_setenv("DBUS_SYSTEM_BUS_ADDRESS",h_cat("unix:path=",qa_path("no-system-bus")));
    h_setenv("G_DEBUG","fatal-criticals");h_setenv("GIO_USE_VFS","local");h_setenv("GST_REGISTRY",qa_path("registry.bin"));
    h_setenv("GST_DEBUG","0");h_setenv("WIREPLUMBER_DEBUG","1");
    h_setenv("PIPEWIRE_CONFIG_DIR",0);h_setenv("PIPEWIRE_CONFIG_NAME",0);
    h_setenv("WIREPLUMBER_CONFIG_DIR",0);h_setenv("PULSE_CLIENTCONFIG",0);h_setenv("PULSE_SINK",0);h_setenv("PULSE_SOURCE",0);
    sd_launch(h_args("dbus-daemon","--session","--nofork","--nopidfile",h_cat("--address=",bus),0));qa_await(qa_path("bus"),10000);
    sd_launch(h_args("pipewire",0,0,0,0,0));qa_await(qa_path("pipewire-0"),10000);
    sd_launch(h_args("wireplumber","-p","policy",0,0,0));sd_launch(h_args("pipewire-pulse",0,0,0,0,0));
    qa_await(qa_path("pulse/native"),10000);
    h_ok(h_args("pactl","load-module","module-null-sink","sink_name=studio","rate=48000",0));
    let sources=h_args("pactl","list","short","sources",0,0);sd_poll(sources,"studio.monitor");
    h_ok(h_args("pactl","set-default-sink","studio",0,0,0));
    h_ok(h_args("pactl","load-module","module-remap-source","source_name=studio_mic","master=studio.monitor",0));
    sd_poll(sources,"studio_mic");h_ok(h_args("pactl","set-default-source","studio_mic",0,0,0));
    sd_poll(h_args("pactl","get-default-source",0,0,0,0),"studio_mic");sd_poll(h_args("pactl","get-default-sink",0,0,0,0),"studio");
    sd_launch(qa_words("gst-launch-1.0 -q audiotestsrc is-live=true volume=0.075 ! audioconvert ! pulsesink device=studio"));
    sd_launch(qa_words("gst-launch-1.0 -q videotestsrc is-live=true pattern=smpte ! video/x-raw,format=RGB,width=640,height=360,framerate=12/1 ! pipewiresink mode=provide stream-properties=props,node.name=CollieTest,media.class=Video/Source"));
    let end=net_now()+10000;
    while net_now()<end{
        let mark=h_mark();let nodes=c_json(h_out(h_ok(h_args("pw-dump",0,0,0,0,0))));let i=0;
        while i<j_count(nodes){
            let item=j_at(nodes,i);let props=cj_get(cj_get(item,"info"),"props");
            if qa_is(props,"node.name","CollieTest"){sd_node=h_int(j_n(item,"id"));return 1;}
            i=i+1;
        }
        h_reset(mark);h_sleep(40);
    }
    h_die("Synthetic PipeWire node missing");
}
fn sd_request(mode){
    let peer=h_spawn(h_args(sd_portal,qa_path("pipewire-0"),sd_node,mode,0,0),"",0);
    h_assert(qa_until(peer,"Ready",3000),h_err(peer));return peer;
}
fn sd_start(){return h_spawn(h_args(qa_bin("collie-stream"),"serve",sd_dir,0,0,0),"",0);}
fn sd_interrupt(method){
    let peer=sd_request(method);let p=sd_start();
    h_assert(qa_until(peer,h_cat("Pending ",method),8000),method);qs_stop(p);
    h_assert(!h_exists(sd_profile),"Interrupted publisher wrote pairing");qa_finish(peer);
}
fn sd_inputs(){return h_count(qa_lines(h_out(h_ok(h_args("pactl","list","short","sink-inputs",0,0)))));}
fn sd_listen(){
    let fd=syscall(319,"Collie audio",1,0,0,0,0);
    h_assert(fd>=0 && !syscall(77,fd,64,0,0,0,0),"Cannot allocate playback counters");
    let buf=syscall(9,0,64,3,1,fd,0);h_assert(buf>0,"Cannot map player progress");
    let before=sd_inputs();let args=h_args(qa_bin("collie-stream"),"view",h_int(fd),"tone","audio",0);
    h_inherit_fd=fd;let p=h_spawn(args,h_read(sd_profile),0);h_inherit_fd=-1;
    let end=net_now()+10000;
    while net_now()<end && (load64(buf)<60 || sd_inputs()<=before){h_assert(!h_pump(p,25),h_err(p));}
    h_assert(load64(buf)>=60 && sd_inputs()>before,"Opus playback did not reach sink");qs_stop(p);
    end=net_now()+10000;while net_now()<end && sd_inputs()!=before{h_sleep(40);}
    h_assert(sd_inputs()==before,"Audio sink not released");syscall(11,buf,64,0,0,0,0);h_close(fd);
}
fn main(argc,argv){
    qa_begin(argc,argv);sd_portal=qa_cc_fixture("portal","tests/collie/portal-fixture.c","gio-unix-2.0");sd_setup();
    sd_dir=qa_path("publisher");let port=qa_port();sd_profile=qs_init(sd_dir,port);
    let cfg=qa_num(qa_str(j_object(),"host","127.0.0.1"),"port",port);
    let sources=qa_one(c_json("{\"id\":\"screen\",\"label\":\"Screen\",\"video\":\"desktop\",\"audio\":\"system\",\"width\":640,\"height\":360}"));
    j_push(sources,c_json("{\"id\":\"mic\",\"label\":\"Input\",\"audio\":\"microphone\"}"));
    j_push(sources,c_json("{\"id\":\"tone\",\"label\":\"Test\",\"audio\":\"test\"}"));
    j_push(sources,c_json("{\"id\":\"named\",\"label\":\"Monitor\",\"audio\":\"system\",\"monitor\":\"studio.monitor\"}"));
    j_save(h_join(sd_dir,"sources.json"),j_set(cfg,"sources",sources));
    sd_interrupt("CreateSession");sd_interrupt("Start");let peer=sd_request("deny");h_check(qa_wait(sd_start(),8000),1,0);h_pump(peer,0);
    h_assert(!h_exists(sd_profile) && !h_has(h_out(peer),"Open "),"Declined portal opened a capture");qa_finish(peer);
    qa_pass("Interrupted and declined portal requests released the publisher");
    peer=sd_request("grant");let pub=qs_serve(sd_dir);h_pump(peer,0);h_assert(!h_has(h_out(peer),"Open "),"Early capture");
    let names=h_args("screen","named","mic",0,0,0);let i=0;
    while i<3{qs_check(qs_probe(sd_profile,h_at(names,i),"audio"),"audio");i=i+1;}
    i=1;while i<=2{
        qs_check(qs_probe(sd_profile,"screen","video"),"video");h_pump(peer,0);
        h_assert(h_equal(h_trim(h_out(peer)+h_len("Ready\n")),h_trim(h_slice("Open 1\nOpen 2\n",i*7))),"Unexpected portal open count");i=i+1;
    }
    qa_pass("Screen reconnect, default and named monitors and virtual microphone");
    sd_listen();qs_stop(pub);qa_finish(peer);qa_pass("Audio reached the virtual sink and shut down cleanly");
    i=h_count(sd_children);while i>0{i=i-1;qa_finish(h_at(sd_children,i));}
    return 0;
}
