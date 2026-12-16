import "capture.flex";
global ls_host=0;
global ls_token=0;
fn ls_match(text){
    let prefix="COLLIE-STREAM-1 ";let start=h_len(prefix);
    if !h_starts(text,prefix) || h_len(text)<start+68 || load8(text+start+64)!=32 ||
        ls_int("CRYPTO_memcmp",ls_token,text+start,64)!=0{return 0;}
    let i=0;
    while i<h_count(ls_feeds){
        let f=h_at(ls_feeds,i);let name=h_cat3(cj_text(load64(f),"id")," ",ls_letter(load64(f+8)));
        if h_equal(text+start+65,name){return f;}i=i+1;
    }
    return 0;
}
fn ls_offer(p){
    let f=ls_match(p+100);if !f || !ls_peer(p,ls_host){return 0;}
    store64(p+72,f);
    let audio=load64(f+8);let codec=1;let pt=96;let history=256;let profile=0;
    if audio{codec=128;pt=111;history=64;}
    else if h_equal(ls_kind(f),"rtsp-h264"){
        // rtph264pay uses STAP-A and FU-A. Without mode 1 a WebRTC
        // decoder may reject this entire track as single-NAL-only.
        codec=0;pt=102;profile="level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e01f";
    }
    let tr=ffi_call_i32(ls_symbol("media_send_track"),load64(p+48),codec,pt,load64(f+24),ls_track_name(audio),profile);
    if tr<0{return 0;}store64(p+64,tr);
    if ls_int("rtcChainRtcpNackResponder",tr,history,0)<0{return 0;}
    if !audio && ls_int("media_watch_pli",load64(p+48),tr,0)<0{return 0;}
    return ls_int("rtcSetLocalDescription",load64(p+56),"offer",0)==0;
}
// Accept -> authenticate -> gather ICE -> offer -> answer -> connected ->
// subscribe -> monitor. Opening a socket alone can never open a camera.
fn ls_step(p,now){
    let phase=load64(p+16);
    if phase!=8 && now>load64(p+40){return 0;}
    if load64(p+48) && ls_int("media_state",load64(p+48),0,0)>=3{return 0;}
    let status=0;
    if phase==1{status=ls_handshake(p,"SSL_accept");}
    if phase==2{
        status=ls_transfer(p,0);if status==1 && !ls_offer(p){return 0;}
    }
    if phase==3{status=ls_sdp(p);}
    if phase==4 || phase==7{status=ls_transfer(p,1);}
    if phase==5{
        status=ls_transfer(p,0);
        if status==1 && !ls_remote(p,p+100,load64(load64(p+72)+8),"answer"){
            h_print(2,h_cat(se,"\n"));return 0;
        }
    }
    if phase==6{
        if !ls_alive(p){return 0;}
        if ls_int("rtcIsOpen",load64(p+64),0,0)&255{
            ls_queue(p,"ok");status=1;
        }
    }
    if phase==7 && status==1{
        let f=load64(p+72);if !ls_start(f){return 0;}
        // Also refresh the first subscriber once the decoder has had time
        // to attach. A client may miss the first IDR during setup.
        if !load64(f+8){store64(f+96,1);}
        store64(f+72,load64(f+72)+1);store64(p+80,1);
    }
    if phase==8{
        if !load64(load64(p+72)+8) && ls_int("media_take_pli",load64(p+48),0,0){store64(load64(p+72)+96,1);}
        return ls_alive(p);
    }
    if status<0{return 0;}
    if status==1{store64(p+16,phase+1);store64(p+40,now+12000);}
    return 1;
}
fn ls_listen(listener){
    let watched=h_take(16);let signal=h_take(128);
    store64(watched,listener|(1<<32));store64(watched+8,ls_signal|(1<<32));
    let floor=h_mark();let ticks=0;let wait=0;
    while 1{
        let ready=syscall(7,watched,2,wait,0,0,0);
        if ready>0 && load8(watched+14){syscall(0,ls_signal,signal,128,0,0,0);return 0;}
        if ready>0 && load8(watched+6){
            let fd=syscall(288,listener,0,0,0x80800,0,0);
            if fd>=0{
                let i=0;while i<16 && load64(ls_peers+i*32872){i=i+1;}
                if i<16{ls_open(ls_peers+i*32872,fd);}else{h_close(fd);}
            }
        }
        let now=ls_now();wait=200;
        if ls_has_portal{ls_int("g_main_context_iteration",0,0,0);}
        let i=0;while i<16{
            let p=ls_peers+i*32872;
            if load64(p){
                wait=3;
                if !ls_step(p,now){
                    if load64(p+72) && load64(p+16)!=8{
                        h_print(2,h_cat3("WebRTC setup stopped at phase ",h_int(load64(p+16)),"\n"));
                    }
                    ls_disconnect(p);
                }
            }
            i=i+1;
        }
        i=0;while i<h_count(ls_feeds){
            let f=h_at(ls_feeds,i);
            if load64(f+72) && ls_pump(f,now)>=96{wait=0;}
            i=i+1;
        }
        ticks=ticks+1;if ticks>=128{h_reset(floor);ticks=0;}
    }
    return 0;
}
fn ls_serve(dir,config,raw){
    let profile=ls_issue(dir,config,raw);ls_host=cj_text(profile,"host");ls_token=cj_text(profile,"token");
    let port=h_int(cj_int(profile,"port"));
    let listener=tcp_listen(ls_host,port,16);h_assert(listener>=0,"Cannot listen on this address and port");
    let result=0;
    if ls_prepare(config){
        let data=j_dump(profile);h_assert(stream_profile(data),"Pairing export failed");
        ls_private(h_join(dir,"viewer.colliestream"),data);
        h_print(2,h_cat3("Serving ",ls_host,h_cat3(":",port,". Pair with viewer.colliestream. Stop with Ctrl+C.\n")));
        ls_listen(listener);
    }else{
        // A shutdown while the chooser is open is a normal stop. A denied
        // selection fails startup. Both must release previously chosen screens.
        let signal=h_take(8);store64(signal,ls_signal|(1<<32));
        if syscall(7,signal,1,0,0,0,0)<=0{
            h_print(2,"Screen selection declined or desktop portal unavailable.\n");result=1;
        }
    }
    h_close(listener);
    let i=0;while i<16{let p=ls_peers+i*32872;if load64(p){ls_disconnect(p);}i=i+1;}
    i=0;while i<h_count(ls_feeds){
        let portal=load64(h_at(ls_feeds,i)+32);
        if portal{ls_ptr("xdp_session_close",portal,0,0);ls_ptr("g_object_unref",portal,0,0);}
        i=i+1;
    }
    return result;
}
