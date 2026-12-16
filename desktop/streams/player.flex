// Receiver runs in its own process. Live frames bypass JSON, files and the
// chat engine. Probe mode exercises the same decoders with no display/audio IO.
import "capture.flex";
// Extended audio mappings are optional. A nonzero request serial at +16
// enables a five-second mono tap. No rolling audio history is retained.
global ls_clip_audio=0;
fn ls_wanted(profile,id,audio){
    let rows=j_get(profile,"sources");let i=0;
    while i<j_count(rows){
        let row=j_at(rows,i);
        if h_equal(cj_text(row,"id"),id){return h_has(cj_text(row,"tracks"),ls_letter(audio));}
        i=i+1;
    }
    return 0;
}
fn ls_connect(p,profile,id,audio){
    let request=stream_hello(profile,id,audio);
    let stage=1;let watched=h_take(8);store64(watched,ls_signal|(1<<32));let deadline=ls_now()+25000;
    while ls_now()<deadline && syscall(7,watched,1,3,0,0,0)==0{
        let r=0;
        if stage==1{
            r=ls_handshake(p,"SSL_connect");
            if r==1{
                if !h_equal(ls_pin(0,load64(p)),cj_text(profile,"pin")){return sh_fail("Publisher certificate changed or expired. Pair again.");}
                ls_queue(p,request);
            }
        }
        if stage==2 || stage==5{r=ls_transfer(p,1);}
        if stage==3{
            r=ls_transfer(p,0);
            if r==1{
                store64(p+88,h_has(p+100,"a=rtpmap:102 H264/90000"));
                let bind=0;if h_starts(cj_text(profile,"host"),"127."){bind="127.0.0.1";}
                if !ls_peer(p,bind){return sh_fail("Cannot initialize the WebRTC connection.");}
                if !ls_remote(p,p+100,audio,"offer"){return 0;}
                if ls_int("rtcSetLocalDescription",load64(p+56),"answer",0)!=0{return sh_fail("Cannot negotiate the requested WebRTC track.");}
            }
        }
        if stage==4{r=ls_sdp(p);}
        if stage==6{
            r=ls_transfer(p,0);
            if r==1{
                let track=ls_int("media_track",load64(p+48),0,0);
                if track<0 || !h_equal(p+100,"ok"){return sh_fail("Missing media track.");}
                store64(p+64,track);ls_int("rtcChainRtcpReceivingSession",track,0,0);return 1;
            }
        }
        if r<0{return sh_fail(h_cat("Stream connection failed at step ",h_int(stage)));}
        if r>0{stage=stage+1;}
    }
    return sh_fail("Stream connection timed out.");
}
fn ls_decoder(audio,live,h264){
    let spec=h_buffer();
    h_text(spec,"appsrc name=packets is-live=true do-timestamp=true format=time leaky-type=downstream max-bytes=262144 ");
    h_text(spec,"caps=\"application/x-rtp,media=(string)");
    if audio{h_text(spec,"audio,clock-rate=(int)48000,encoding-name=(string)OPUS,payload=(int)111");}
    else if h264{h_text(spec,"video,clock-rate=(int)90000,encoding-name=(string)H264,payload=(int)102");}
    else{h_text(spec,"video,clock-rate=(int)90000,encoding-name=(string)VP8,payload=(int)96");}
    h_text(spec,"\" ! rtpjitterbuffer latency=75 drop-on-latency=true ! ");
    if audio{
        h_text(spec,"rtpopusdepay ! opusdec plc=true ! audioconvert ! audioresample ! ");
        if live{
            h_text(spec,"tee name=play play. ! queue leaky=downstream max-size-time=150000000 ! pulsesink buffer-time=90000 ");
            h_text(spec,"play. ! queue leaky=downstream max-size-buffers=2 ! ");
            if ls_clip_audio{h_text(spec,"audioconvert ! audioresample ! audio/x-raw,format=S16LE,channels=1,rate=16000 ! ");}
        }
    }else{
        if h264{h_text(spec,"rtph264depay ! h264parse ! avdec_h264 max-threads=3 ! ");}
        else{h_text(spec,"rtpvp8depay ! vp8dec threads=3 ! ");}
        h_text(spec,"videoscale add-borders=true ! videoconvert ! ");
        h_text(spec,"video/x-raw,format=RGBA,width=960,height=540,pixel-aspect-ratio=1/1 ! ");
    }
    h_text(spec,"appsink name=decoded drop=true max-buffers=1 sync=false");
    return ls_ptr("media_parse",h_data(spec),0,0);
}
// A double buffer shared with the desktop renderer. The consumer acknowledges
// the last uploaded image. Skip a display frame under load, never block RTP.
fn ls_decode(p,pipe,bus,input,sink,shared,audio){
    let packet=h_take(2048);let size=h_take(8);let frames=0;let deadline=ls_now()+14000;
    let clip=0;let written=0;let pcm=0;if ls_clip_audio{pcm=h_take(8192);}
    let watched=h_take(8);store64(watched,ls_signal|(1<<32));let wait=0;
    if !ls_int("gst_element_set_state",pipe,4,0){return sh_fail("Cannot start the decoder.");}
    while ls_now()<deadline{
        let ready=syscall(7,watched,1,wait,0,0,0);
        if ready>0{return 1;}
        if ready<0 && ready!=-4{return sh_fail("Playback polling failed.");}
        if !ls_alive(p) || ls_int("media_state",load64(p+48),0,0)>=3{return sh_fail("Stream disconnected.");}
        if !ls_int("media_poll",bus,0,0){return sh_fail("Playback failed. Check the installed decoders and audio output.");}
        let count=0;let more=1;
        while more && count<96{
            store64(size,2048);
            let result=ffi_call_i32(ls_receive,load64(p+64),packet,size,0,0,0);
            if result==-3{more=0;}
            else if result<0 || load64(size)>2048{return sh_fail("Cannot read WebRTC media.");}
            else{
                // Ignore RTCP reports. The media handler processes them.
                if load64(size)>=12 && (load8(packet+1)<192 || load8(packet+1)>223){
                    if !ffi_call_i32(ls_push,input,packet,load64(size),0,0,0){return sh_fail("Cannot queue media.");}
                }
                count=count+1;
            }
        }
        wait=3;if more{wait=0;}
        let pixels=0;
        if shared && !audio && load64(shared)==load64(shared+8){pixels=shared+64+(frames%2)*2073600;}
        let capacity=2073600;
        if ls_clip_audio{
            let request=load64(shared+16);
            if request!=clip{
                if written{h_zero(shared+64,written);}
                written=0;clip=request;store64(shared+24,0);
            }
            if clip && written<160000{capacity=8192;pixels=pcm;}
        }
        let got=ffi_call_i32(ls_pull,sink,pixels,capacity,0,0,0);
        if got<0 || (got && !audio && got!=2073600){return sh_fail("Invalid decoded frame.");}
        if got>0{
            if ls_clip_audio && pixels && clip==load64(shared+16){
                let n=got;if written+n>160000{n=160000-written;}
                h_copy(shared+64+written,pcm,n);written=written+n;
                if written==160000{store64(shared+24,clip);}
            }
            deadline=ls_now()+14000;
            if !shared || audio || pixels{
                frames=frames+1;if shared{store64(shared,frames);}
            }
            if !shared && frames>=15{
                h_print(1,h_cat3("Decoded 15 ",ls_track_name(audio)," buffers.\n"));return 1;
            }
        }
    }
    return sh_fail("No usable media received.");
}
fn ls_play(profile,id,audio,shared){
    if !ls_wanted(profile,id,audio){return sh_fail("This track is not in the pairing.");}
    let p=h_zero(h_take(32872),32872);
    let fd=tcp_connect(cj_text(profile,"host"),h_int(cj_int(profile,"port")),6000);
    if fd<0 || !ls_open(p,fd){return sh_fail("Could not reach the publisher.");}
    let ok=0;
    if ls_connect(p,profile,id,audio){
        let pipe=ls_decoder(audio,shared,load64(p+88));
        if pipe{
            let bus=ls_ptr("gst_element_get_bus",pipe,0,0);
            let input=ls_ptr("gst_bin_get_by_name",pipe,"packets",0);let sink=ls_ptr("gst_bin_get_by_name",pipe,"decoded",0);
            if bus && input && sink{ok=ls_decode(p,pipe,bus,input,sink,shared,audio);}
            ls_int("gst_element_set_state",pipe,1,0);ls_unref(input);ls_unref(sink);ls_unref(bus);ls_unref(pipe);
        }else{sh_fail("GStreamer playback plugins unavailable.");}
    }
    ls_close(p);return ok;
}
fn ls_client(argv,path,id,medium,live){
    let raw=0;let buffer=-1;
    if live{
        buffer=stream_decimal(path,65535);h_assert(buffer>=3,"Missing stream buffer");
        raw=h_take(8193);let size=0;let more=1;
        while more && size<8193{
            let n=syscall(0,0,raw+size,8193-size,0,0,0);
            if !n{more=0;}else if n>0{size=size+n;}else{h_assert(n==-4,"Cannot read stream pairing");}
        }
        h_assert(size>0 && size<=8192,"Missing stream pairing");store8(raw+size,0);
        h_assert(h_len(raw)==size,"Invalid stream pairing");
    }else{raw=ls_read(path,8192);}
    let profile=stream_profile(raw);h_assert(profile,"Invalid stream pairing file");
    let audio=h_equal(medium,"audio");h_assert(audio || h_equal(medium,"video"),"Select video or audio");
    let shared=0;
    if live{
        h_assert(syscall(157,1,9,0,0,0,0)==0 && syscall(110,0,0,0,0,0,0)!=1,"Viewer detached");
        let bytes=64;if !audio{bytes=4147264;}
        let st=h_take(144);h_assert(syscall(5,buffer,st,0,0,0,0)==0,"Missing stream buffer");
        if audio && load64(st+48)==160064{bytes=160064;ls_clip_audio=1;}
        h_assert(load64(st+48)==bytes,"Missing stream buffer");
        shared=syscall(9,0,bytes,3,1,buffer,0);h_assert(shared>0,"Cannot map stream buffer");h_close(buffer);
    }
    ls_runtime(argv,0);let ok=ls_play(profile,id,audio,shared);ls_finish();
    if !ok{if se{h_print(2,h_cat(se,"\n"));}return 1;}return 0;
}
