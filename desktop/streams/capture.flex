import "transport.flex";
global ls_feeds=0;
global ls_peers=0;
global ls_packet=0;
global ls_has_portal=0;
// A feed is a configured source track. Slots store row, audio, pipeline spec,
// SSRC, portal session, PipeWire fd, pipeline, bus, appsink, viewers,
// deadline, last forced keyframe time and pending keyframe request.
fn ls_kind(feed){
    if load64(feed+8){return cj_text(load64(feed),"audio");}return cj_text(load64(feed),"video");
}
fn ls_track_name(audio){if audio{return "audio";}return "video";}
fn ls_letter(audio){if audio{return "a";}return "v";}
fn ls_feed_log(feed,prefix){
    h_print(2,prefix);h_print(2,ls_track_name(load64(feed+8)));h_print(2," ");
    h_print(2,cj_text(load64(feed),"id"));h_print(2,"\n");return 0;
}
// Only constants and range-checked integers go to gst_parse_launch. Assign
// RTSP locations and local device names separately via typed properties.
fn ls_encoder(row,kind,audio,ssrc){
    let spec=h_buffer();
    if h_equal(kind,"test"){
        if audio{h_text(spec,"audiotestsrc is-live=true volume=0.075 wave=sine ! ");}
        else{h_text(spec,h_cat3("videotestsrc is-live=true pattern=ball ! video/x-raw,framerate=",h_int(cj_int(row,"fps")),"/1 ! "));}
    }else if h_equal(kind,"desktop"){
        h_text(spec,"pipewiresrc name=input do-timestamp=true keepalive-time=350 ! ");
    }else if h_equal(kind,"webcam"){
        h_text(spec,"v4l2src name=input do-timestamp=true ! decodebin ! ");
    }else if ls_rtsp(kind){
        h_text(spec,"rtspsrc name=input protocols=tcp latency=150 drop-on-latency=true tcp-timeout=7000000 ");
        h_text(spec,h_cat3("input. ! application/x-rtp,media=",ls_track_name(audio)," ! "));
        if !h_equal(kind,"rtsp-h264"){h_text(spec,"decodebin ! ");}
    }else{
        h_text(spec,"pulsesrc name=input ! ");
    }
    if h_equal(kind,"rtsp-h264"){
        // Preserve the camera's compressed video. Normalize access units,
        // repeat SPS/PPS at IDR frames and packetize to the WebRTC MTU.
        h_text(spec,"rtph264depay wait-for-keyframe=true request-keyframe=true ! h264parse ! ");
        h_text(spec,"video/x-h264,alignment=au,stream-format=byte-stream,profile=(string){ constrained-baseline, baseline } ! ");
        h_text(spec,"rtph264pay pt=102 config-interval=-1 aggregate-mode=zero-latency ");
    }else if audio{
        h_text(spec,"queue leaky=downstream max-size-time=120000000 ! audioconvert ! audioresample ! ");
        h_text(spec,"audio/x-raw,rate=48000,channels=2 ! opusenc bitrate=96000 frame-size=20 ");
        h_text(spec,"inband-fec=true packet-loss-percentage=3 ! rtpopuspay pt=111 ");
    }else{
        let fps=h_int(cj_int(row,"fps"));
        h_text(spec,"queue max-size-buffers=2 max-size-time=0 max-size-bytes=0 leaky=downstream ! ");
        h_text(spec,h_cat3("videorate max-rate=",fps," ! videoconvert ! videoscale add-borders=true ! "));
        h_text(spec,"video/x-raw,format=I420,pixel-aspect-ratio=1/1,width=");
        h_text(spec,h_cat3(h_int(cj_int(row,"width")),",height=",h_int(cj_int(row,"height"))));
        h_text(spec," ! vp8enc deadline=1 threads=3 cpu-used=8 lag-in-frames=0 end-usage=cbr target-bitrate=");
        h_text(spec,h_cat3(h_int(cj_int(row,"bitrate")*1000)," keyframe-max-dist=",fps));
        h_text(spec," ! rtpvp8pay pt=96 picture-id-mode=15-bit ");
    }
    h_text(spec,h_cat3("mtu=1150 ssrc=",h_int(ssrc)," ! appsink name=encoded sync=false max-buffers=64"));
    return h_data(spec);
}
fn ls_feed(row,audio){
    let f=h_zero(h_take(104),104);store64(f,row);store64(f+8,audio);store64(f+40,-1);
    let kind=ls_kind(f);if !h_len(kind){return 0;}
    let id=0;while !id || id==4294967295{
        h_assert(syscall(318,f+24,4,0,0,0,0)==4,"Cannot allocate an RTP stream");id=load64(f+24);
    }
    store64(f+16,ls_encoder(row,kind,audio,id));
    if h_equal(kind,"desktop"){
        ls_feed_log(f,"Select a window or screen for ");
        let session=ls_ptr("media_choose_screen",ls_signal,0,0);
        if !session{return -1;}
        store64(f+32,session);ls_has_portal=1;
    }
    h_add(ls_feeds,f);return 1;
}
fn ls_prepare(config){
    ls_feeds=h_vec();ls_peers=h_zero(h_take(16*32872),16*32872);ls_packet=h_take(2048);
    let rows=j_get(config,"sources");let i=0;
    while i<j_count(rows){
        if ls_feed(j_at(rows,i),0)<0{return 0;}
        ls_feed(j_at(rows,i),1);i=i+1;
    }
    return 1;
}
fn ls_unref(obj){if obj{ls_ptr("gst_object_unref",obj,0,0);}return 0;}
fn ls_stop(f){
    if load64(f+48){
        ls_int("gst_element_set_state",load64(f+48),1,0);
        ls_unref(load64(f+64));ls_unref(load64(f+56));ls_unref(load64(f+48));h_close(load64(f+40));
        store64(f+40,-1);store64(f+48,0);store64(f+56,0);store64(f+64,0);
        ls_feed_log(f,"Stopped ");
    }
    return 0;
}
fn ls_start(f){
    if load64(f+48){return 1;}
    let pipe=ls_ptr("media_parse",load64(f+16),0,0);
    if !pipe{ls_feed_log(f,"Check GStreamer plugins for ");return 0;}
    store64(f+48,pipe);let input=ls_ptr("gst_bin_get_by_name",pipe,"input",0);
    let kind=ls_kind(f);let row=load64(f);
    if input{
        if h_equal(kind,"desktop"){store64(f+40,ls_int("media_screen_fd",load64(f+32),input,0));}
        if h_equal(kind,"webcam"){ls_ptr("media_property",input,"device",cj_text(row,"device"));}
        if ls_rtsp(kind){
            ls_ptr("media_rtsp_track",input,ls_track_name(load64(f+8)),0);
            ls_ptr("media_property",input,"location",cj_text(row,"url"));
        }
        if h_equal(kind,"system"){
            let monitor=cj_text(row,"monitor");if !h_len(monitor){monitor="@DEFAULT_MONITOR@";}
            ls_ptr("media_property",input,"device",monitor);
        }
        ls_unref(input);
    }
    let sink=ls_ptr("gst_bin_get_by_name",pipe,"encoded",0);store64(f+64,sink);
    let bus=ls_ptr("gst_element_get_bus",pipe,0,0);store64(f+56,bus);
    if !bus || !sink || (!input && !h_equal(kind,"test")) || (load64(f+32) && load64(f+40)<0) ||
        !ls_int("gst_element_set_state",pipe,4,0){return ls_stop(f);}
    ls_feed_log(f,"Started ");store64(f+80,ls_now()+12000);
    store64(f+88,ls_now());store64(f+96,0);return 1;
}
fn ls_disconnect(p){
    let feed=load64(p+72);
    if load64(p+80){
        store64(feed+72,load64(feed+72)-1);if !load64(feed+72){ls_stop(feed);}
    }
    return ls_close(p);
}
fn ls_end_feed(f){
    let i=0;while i<16{
        let p=ls_peers+i*32872;
        if load64(p) && load64(p+72)==f{ls_disconnect(p);}
        i=i+1;
    }
    return 0;
}
// Drain a bounded burst. Each subscriber gets SRTP protection on its own
// track. No raw image copies or per-packet heap allocations on this path.
fn ls_pump(f,now){
    if now>load64(f+80) || !ls_int("media_poll",load64(f+56),0,0){
        ls_feed_log(f,"Source lost, check device access and codecs for ");return ls_end_feed(f);
    }
    // Low-motion screens can have a very low frame rate. Bound join and
    // loss recovery by wall time, coalescing PLI bursts across viewers.
    if !load64(f+8) && now-load64(f+88)>=250 &&
        (load64(f+96) || now-load64(f+88)>=2500){
        ls_int("media_keyframe",load64(f+64),0,0);store64(f+88,now);store64(f+96,0);
    }
    let count=0;while count<96{
        let bytes=ffi_call_i32(ls_pull,load64(f+64),ls_packet,2048,0,0,0);
        if bytes==0{return count;}
        if bytes<0{return ls_end_feed(f);}
        store64(f+80,now+12000);
        let i=0;while i<16{
            let p=ls_peers+i*32872;
            if load64(p) && load64(p+80) && load64(p+72)==f{
                if ffi_call_i32(ls_send,load64(p+64),ls_packet,bytes,0,0,0)<0 &&
                    !(ls_int("rtcIsOpen",load64(p+64),0,0)&255){ls_disconnect(p);}
            }
            i=i+1;
        }
        if !load64(f+72){return 0;}count=count+1;
    }
    return count;
}
