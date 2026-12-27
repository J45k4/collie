// Real loopback WebRTC, RTSP and desktop integration, no external sources.
import "lib/qa-streams.flex";
import "lib/qa-tls.flex";
import "../tests/collie/rtsp-camera.flex";
global st_dir=0;
global st_path=0;
global st_pair=0;
global st_cli=0;
global st_profile=0;
global st_private=0;

fn st_tls(){return qt_client(j_n(st_profile,"port"),j_s(st_profile,"pin"),h_join(st_dir,"cert.pem"));}
fn st_frame(peer,n,body){
    let header=h_zero(h_take(4),4);store8(header+2,n>>8);store8(header+3,n);
    h_assert(qt_write(peer,header,4) && (!body || qt_write(peer,body,n)),"Cannot send test frame");
}
fn st_rejected(peer){
    let ret=qt_int("SSL_read",peer,h_take(4),1);let err=qt_int("SSL_get_error",peer,ret,0);
    h_assert(ret<=0 && err!=2 && err!=3,"Invalid stream request was not closed promptly");qt_close(peer);
}
fn st_bad(){
    let byte=h_take(1);store8(byte,22);let partial=tcp_connect("127.0.0.1",h_int(j_n(st_profile,"port")),3000);
    h_assert(partial>=0 && tcp_write(partial,byte,1,net_now()+2000),"No partial peer");
    let tls=st_tls();st_frame(tls,32769,0);st_rejected(tls);
    tls=st_tls();st_frame(tls,4,"bad!");st_rejected(tls);
    tls=st_tls();st_frame(tls,0,0);st_rejected(tls);h_close(partial);
    let hello=h_cat3("COLLIE-STREAM-1 ",j_s(st_profile,"token")," direct v");
    tls=st_tls();st_frame(tls,h_len(hello),hello);
    let prefix=h_take(4);h_assert(qt_read(tls,prefix,4) && !load8(prefix) && !load8(prefix+1),"Invalid offer frame");
    let size=load8(prefix+2)*256+load8(prefix+3);
    h_assert(size>0 && size<=32768,"Bad offer length");let sdp=h_take(size+1);store8(sdp+size,0);
    h_assert(qt_read(tls,sdp,size) && h_has(sdp,"a=sendonly") && h_has(sdp,"a=rtpmap:102 H264/90000") && h_has(sdp,"packetization-mode=1") && h_has(sdp,"profile-level-id=42e01f"),"Expected one-way Android-compatible H.264 offer");
    let reverse=h_replace(sdp,"a=sendonly","a=sendrecv");st_frame(tls,h_len(reverse),reverse);st_rejected(tls);
}
fn st_expect_failure(args){h_assert(h_status(h_run(args))>0,"Invalid stream request succeeded or crashed");}
fn st_config(port){
    st_dir=qa_path("publisher");st_cli=qa_bin("collie-stream");st_path=h_join(st_dir,"sources.json");
    st_expect_failure(h_args(st_cli,"init",st_dir,"8.8.8.8",h_int(port),0));h_assert(!h_exists(st_dir),"Invalid setup persisted");
    st_pair=qs_init(st_dir,port);qa_private(st_dir);
    h_assert(h_equal(h_trim(h_read(h_join(st_dir,".gitignore"))),"*"),"Credentials not excluded");
    let cfg=qa_load(st_path);let demo=j_at(j_need(cfg,"sources"),0);
    let variants=c_json("[{\"width\":4096},{\"audio\":\"speaker\"},{\"video\":\"webcam\",\"device\":\"/etc/passwd\"},{\"url\":\"rtsp://hidden\"},{\"id\":\"bad id\"},{\"fps\":1.5},{\"label\":\"\"}]");
    let i=-1;while i<=j_count(variants){
        let items=j_array();
        if i<0{j_push(items,demo);j_push(items,demo);}
        else if i<j_count(variants){j_push(items,qa_merge(j_copy(demo),j_at(variants,i)));}
        j_set(cfg,"sources",items);j_save(st_path,cfg);st_expect_failure(h_args(st_cli,"check",st_dir,0,0,0));i=i+1;
    }
    qa_pass("Private setup, duplicate source and invalid configuration checks");
    return demo;
}
fn st_secret_check(text){
    let i=0;while i<h_count(st_private){
        h_assert(!h_has(text,h_at(st_private,i)),"Stream credential reached UI or logs");i=i+1;
    }
}
fn st_invalid(profile){
    let variants=c_json("[{\"host\":\"127.0.0.1:99\"},{\"sources\":[]},{\"port\":22},{\"format\":\"other\"}]");
    j_push(variants,qa_str(j_object(),"pin",h_repeat("0",64)));j_push(variants,qa_str(j_object(),"token",h_repeat("1",64)));
    let wrong=qa_path("invalid.colliestream");let i=0;while i<j_count(variants){
        j_save(wrong,qa_merge(j_copy(profile),j_at(variants,i)));st_expect_failure(h_args(st_cli,"probe",wrong,"demo","video",0));i=i+1;
    }
}
fn st_texture(){
    let key="media-surface";let send=qa_right("composer-send");
    let delta=qa_w(key)*9-qa_h(key)*16;
    if h_len(cj_text(qa_state,"window_mode")){
        h_assert(qa_x(key)>=qa_x("mini-panel") && qa_right(key)<=qa_right("mini-panel") &&
            qa_y(key)>=qa_y("mini-scroll") && qa_bottom(key)<=qa_bottom("mini-scroll") &&
            qa_bottom(key)<=qa_height,"Video clipped by window");
        qa_shows("media-stop composer-draft window-message");
    }else{
        h_assert(send>=352 && send<qa_x(key) && qa_w(key)>=640 && qa_right(key)<=1280 && delta>-32 && delta<32,"Video area displaced chat or stretched");
    }
    let colors=h_take(41*8);let count=0;let saturated=0;let bright=0;let black=0;let y=qa_y(key);let bottom=qa_bottom(key);
    let left=qa_x(key);let right=qa_right(key);
    while y<bottom{
        let x=left;while x<right{
            let rgb=qa_rgb(x,y);let r=rgb>>16;let g=(rgb>>8)&255;let b=rgb&255;
            if r>220 && g>220 && b>220{bright=bright+1;}
            if r<6 && g<6 && b<6{black=black+1;}
            if r-g>130 || g-r>130 || r-b>130 || b-r>130 || g-b>130 || b-g>130{saturated=1;}
            if count<41{let i=0;while i<count && load64(colors+i*8)!=rgb{i=i+1;}if i==count{store64(colors+i*8,rgb);count=count+1;}}
            x=x+4;
        }
        y=y+4;
    }
    if cj_int(qa_state,"media_video")==4{
        // The second host sends a white ball moving over black, not color bars.
        h_assert(bright>2 && black>100 && !saturated,"Missing switched test pattern");
    }else{h_assert(count>40 && saturated,"Empty camera texture");}
}
fn st_desktop(second){
    qa_select("main");qa_session("main",c_json("{\"cards\":[{\"kind\":\"user\",\"text\":\"Let's plan the studio setup.\"}],\"navigation\":{\"page\":\"chat\",\"draft\":\"Main draft\"}}"));
    qa_pair(qa_extra,"--stream-profile",st_pair);qa_pair(qa_extra,"--stream-profile",second);
    qa_click(80,"chat-apps","apps");qa_click(220,"app-open-streams","launch_app");qs_select(420,"video",1);
    let names=h_args("desktop-rtsp","floating","inline","switched","closed",0);let run=0;
    while run<5{
        let events=qa_events;qa_replay(h_at(names,run),170+run*30);qa_events=events;
        st_secret_check(j_dump(qa_state));st_secret_check(j_dump(qa_rows));
        h_assert(qa_is(qa_state,"draft","Main draft") && j_count(j_need(qa_state,"cards"))==1,"Stream changed the chat");
        h_assert(!h_exists(h_join(qa_data,"stream-pairings.json")),"Temporary pairing persisted");
        let hosts=j_object();let src=j_need(qa_state,"media_sources");let i=0;
        while i<j_count(src){qa_flag(hosts,j_s(j_at(src,i),"host"),1);i=i+1;}
        h_assert(h_count(j_value(hosts))==2,"Expected two independently paired hosts");
        if run<3{
            h_assert(cj_int(qa_state,"media_video_live") && !cj_int(qa_state,"media_audio"),"Camera did not play independently");
            st_texture();
            if !run{qa_click(1200,"window-detach","window_detach");}
            else if run==1{qa_shows("window-resize");qa_click(1750,"window-dock","window_dock");}
            else{qa_shows("window-detach");qa_hides("window-resize");qs_select(2200,"video",4);}
        }else if run==3{
            h_assert(cj_int(qa_state,"media_video")==4 && cj_int(qa_state,"media_video_live") && qa_visible("media-surface"),"Source switch failed");
            st_texture();qa_click(3100,"mini-close","mini_close");
        }else{h_assert(!h_len(cj_text(qa_state,"mini_open")) && !cj_int(qa_state,"media_video") && !qa_visible("media-surface"),"Closing did not stop playback");}
        run=run+1;
    }
}
fn st_started(p){
    h_pump(p,0);return h_has(h_out(p),"Started ") || h_has(h_err(p),"Started ");
}
fn st_invalidated(old){
    let p=qs_serve(st_dir);st_expect_failure(h_args(st_cli,"probe",old,"demo","video",0));
    h_assert(!st_started(p),"Stale pairing started capture");return p;
}
fn main(argc,argv){
    qa_gui(argc,argv,1280,800);let seconds=h_number(qa_opt("--soak-seconds","0"));
    h_assert(!seconds || seconds>=30,"A soak takes at least 30 seconds");
    let demo=st_config(qa_port());let url=cam_start();let cfg=qa_load(st_path);
    let camera=qa_str(c_json("{\"id\":\"camera\",\"label\":\"Studio camera\",\"video\":\"rtsp\",\"audio\":\"rtsp\",\"fps\":15}"),"url",url);
    let direct=qa_str(c_json("{\"id\":\"direct\",\"label\":\"Camera passthrough\",\"video\":\"rtsp-h264\"}"),"url",url);
    let sources=qa_one(camera);j_push(sources,qa_num(qa_str(j_copy(demo),"label","Test pattern"),"fps",8));j_push(sources,direct);
    j_set(cfg,"sources",sources);j_save(st_path,cfg);h_ok(h_args(st_cli,"check",st_dir,0,0,0));
    let pub=qs_serve(st_dir);qa_private(st_pair);let raw=h_read(st_pair);st_profile=c_json(raw);
    h_assert(!h_has(raw,url) && !h_has(raw,"rtsp") && !h_has(raw,"device"),"Capture endpoint leaked");
    st_private=h_args(url,j_s(st_profile,"token"),j_s(st_profile,"pin"),h_trim(h_read(h_join(st_dir,"viewer.key"))),0,0);
    st_bad();h_assert(qa_until(pub,"single one-way track",3000),"Invalid direction accepted");st_invalid(st_profile);
    st_expect_failure(h_args(st_cli,"rotate",st_dir,0,0,0));h_assert(!st_started(pub),"Capture started without a valid viewer");
    qa_pass("Pinned certificate, malformed frames, one-way offer and no early capture");
    let first=qs_probe(st_pair,"demo","video");let second=qs_probe(st_pair,"demo","video");let audio=qs_probe(st_pair,"demo","audio");
    qs_check(first,"video");qs_check(second,"video");qs_check(audio,"audio");
    h_assert(qa_until(pub,"Stopped video demo",8000),"Test video left open");
    let log=h_cat(h_out(pub),h_err(pub));let ix=h_find(log,"Started video demo");
    h_assert(ix>=0 && !h_has(log+ix+1,"Started video demo"),"Expected a single shared encoder");
    qa_pass("Shared video and independent Opus audio");
    first=qs_probe(st_pair,"camera","video");audio=qs_probe(st_pair,"camera","audio");
    qs_check(first,"video");qs_check(audio,"audio");
    h_assert(qa_until(pub,"Stopped video camera",8000) && qa_until(pub,"Stopped audio camera",8000),"Camera still attached");
    qs_check(qs_probe(st_pair,"direct","video"),"video");qa_pass("RTSP H.264 and PCMU transcode plus native passthrough");
    let other=qa_path("other");let viewer=qs_init(other,qa_port());let alt=qs_serve(other);let profile=qa_load(viewer);
    h_add(st_private,j_s(profile,"token"));h_add(st_private,j_s(profile,"pin"));st_desktop(viewer);
    h_assert(qa_until(alt,"Stopped video demo",8000),"Switched feed left open");qs_stop(alt);qs_stop(pub);
    st_secret_check(h_cat(h_out(pub),h_err(pub)));cam_stop();
    qa_pass("Desktop texture, cross-host switching, draft, stop and privacy");
    let old=qa_path("old.colliestream");h_save(old,raw);j_set(cfg,"sources",qa_one(demo));j_save(st_path,cfg);
    qs_stop(st_invalidated(old));qa_copy(st_pair,old);h_ok(h_args(st_cli,"rotate",st_dir,0,0,0));
    pub=st_invalidated(old);qs_check(qs_probe(st_pair,"demo","audio"),"audio");qs_stop(pub);
    qa_pass("Reconfiguration and revocation invalidate earlier pairings");
    if seconds{qs_soak(seconds);}
    return 0;
}
