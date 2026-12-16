// Capture the disposable compositor only. The observer runs in parallel, so
// slow media turns cannot interrupt the video clock or block the guest.
import "astra.flex";
import "../../scripts/lib/qa-desktop.flex";

fn demo_socket(dir,prefix){
    let names=h_entries(dir);let i=0;
    while i<h_count(names){
        let name=h_at(names,i);i=i+1;
        if h_starts(name,prefix){
            let path=h_join(dir,name);let stat=h_take(144);
            if !syscall(6,path,stat,0,0,0,0) && (load64(stat+24)&0xf000)==0xc000{return path;}
        }
    }
    return 0;
}
fn demo_review(){
    let pid=syscall(57,0,0,0,0,0,0);h_assert(pid>=0,"Cannot start observer");
    if !pid{
        syscall(157,1,9,0,0,0,0);h_close_inherited();
        let result=demo_dialog();syscall(231,result,0,0,0,0,0);
    }
    return pid;
}
fn demo_record(args,device,duration){
    let before=h_env;let runtime=qa_dir("wayland");
    h_setenv("XDG_RUNTIME_DIR",runtime);h_setenv("WLR_BACKENDS","headless");h_setenv("WLR_RENDERER","pixman");
    h_setenv("WLR_LIBINPUT_NO_DEVICES","1");h_setenv("WLR_HEADLESS_OUTPUTS","1");
    h_setenv("SDL_VIDEODRIVER","wayland");h_setenv("SWAYSOCK",0);h_setenv("I3SOCK",0);
    h_setenv("DISPLAY",0);h_setenv("WAYLAND_DISPLAY",0);h_setenv("DBUS_SESSION_BUS_ADDRESS",0);
    let config=qa_path("sway.conf");
    h_save(config,"xwayland disable\noutput HEADLESS-1 mode 1200x720@60Hz\ndefault_border none\nseat seat0 fallback true\nseat seat0 hide_cursor 100\n");
    let sway=h_spawn(h_args("sway","--unsupported-gpu","-c",config,0,0),"",0);
    let end=net_now()+8000;let display=0;let ipc=0;
    while !display || !ipc{
        h_assert(!h_pump(sway,40) && net_now()<end,"Cannot start a private compositor");
        display=demo_socket(runtime,"wayland-");ipc=demo_socket(runtime,"sway-ipc.");
    }
    h_setenv("WAYLAND_DISPLAY",display);
    let encode=h_args("ffmpeg","-v","error","-y","-f","image2pipe");
    qa_append(encode,h_args("-vcodec","ppm","-framerate","15","-i","pipe:0"));
    qa_append(encode,h_args("-c:v","libx264","-threads","3","-preset","veryfast"));
    qa_append(encode,h_args("-crf","15","-pix_fmt","yuv420p","-movflags","+faststart"));
    h_add(encode,qa_path("desktop.mp4"));let encoder=h_spawn(encode,0,0);
    let app=h_spawn(args,"",0);let start=net_now();let frames=0;let done=0;let sample=0;let samples=0;
    let review=0;let labels=0;let status=h_take(8);let saved=h_join(qa_data,"sessions/main/session.json");
    while !h_pump(app,0){
        h_assert(net_now()-start<duration+15000,"Demo window did not finish");
        h_assert(!h_pump(sway,0) && !h_pump(encoder,0),"Recording stopped early");
        if device{h_assert(!h_pump(device,0),"Container exited during recording");}
        let mark=h_mark();
        let grab=h_ok(h_args("grim","-t","ppm","-o","HEADLESS-1","-"));
        let rgb=h_out(grab);let bytes=h_size(load64(grab+16));
        h_assert(bytes>=1200*720*3 && h_starts(rgb,"P6"),"Invalid compositor frame");
        let now=net_now();
        if demo_auth && device{
            if !sample && h_has(h_err(device),"Inspect cookie dialog"){sample=now+450;}
            if sample && samples<3 && now>=sample{
                h_save_bytes(qa_path(h_cat3("buttons-",h_int(samples),".ppm")),rgb,bytes,384);
                samples=samples+1;sample=now+500;
                if samples==3{review=demo_review();}
            }
            if review>0 && syscall(61,review,status,1,0,0,0)==review{
                if !(load64(status)&65535) && h_exists(qa_path("labels")){
                    h_save(qa_path("box/reject-left"),"");labels=1;
                }else{h_save(qa_path("box/stop"),"");}
                review=-1;
            }
            if !done && frames%4==0 && h_exists(saved){
                let messages=cj_array(qa_load(saved),"messages");
                if j_count(messages) && qa_is(qa_last(messages),"role","assistant"){done=now+3000;}
            }
            if done>0 && now>=done{h_ok(h_args("swaymsg","-s",ipc,"kill",0,0));done=-1;}
        }
        let due=1+((net_now()-start)*15+500)/1000;
        while frames<due{qa_write(encoder,rgb,bytes);frames=frames+1;}
        let pause=start+frames*1000/15-net_now();if pause>0{h_sleep(pause);}
        h_reset(mark);
    }
    if review>0{syscall(62,review,9,0,0,0,0);qa_status(review);}
    qa_eof(encoder);h_check(qa_wait(encoder,15000),0,0);qa_finish(sway);
    h_env=before;h_check(h_wait(app),0,0);
    if labels{return h_read(qa_path("labels"));}return 0;
}
