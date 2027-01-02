// Track selection and playback policy are shared. Platform adapters own the
// protected pairing bytes, media tracks and a single native video surface.
import "mini-model.flex";
import "../lib/stream-profile.flex";

// Private utility call. The Android file picker calls the stock entry point
// directly, never the active user-authored UI or the conversation bridge.
fn cu_media_profile(request){
    let catalog=stream_catalog(cj_text(request,"saved"),cj_text(request,"text"),cj_text(request,"forget"));
    if !catalog{return c_error("Invalid stream pairing file or too many devices.");}
    let command=cj_get(request,"command");
    if command{
        let target=stream_target(catalog,command);
        if !target{return c_error("Stream source changed.");}return target;
    }
    return catalog;
}
fn cu_media_visible(state){
    return cj_int(state,"streams_ready") && h_equal(cj_text(state,"mini_open"),"streams") &&
        h_equal(cj_text(state,"page"),"chat") && !cj_int(state,"thread_id") && !h_len(cj_text(state,"pending_session_id"));
}
fn cu_media_reset(){
    cu_int("media_video",0);cu_int("media_audio",0);cu_int("media_video_live",0);cu_int("media_audio_live",0);
    cu_int("media_forget",0);cu_int("media_clip_seconds",0);cu_set("media_error","");return 0;
}
fn cu_media_row(id){
    let rows=cu_a("media_sources");if id<1 || id>j_count(rows){return 0;}return j_at(rows,id-1);
}
fn cu_media_event(action,id,type,key){
    let none=cu_command("none");
    if h_equal(action,"media_listen") && h_equal(key,"preview-sound") && h_equal(type,"click") &&
        cu_n("sample_available") && h_len(cu_audio_id(cu_state)){return cu_command("media_listen");}
    if !cu_media_visible(cu_state) || !h_equal(type,"click"){return none;}
    if h_equal(action,"media_pair") && h_equal(key,"media-pair"){
        cu_media_reset();return cu_command("media_pair");
    }
    if h_equal(action,"media_stop") && h_equal(key,"media-stop"){
        cu_media_reset();return cu_command("media_stop");
    }
    if h_equal(action,"media_clip") && h_equal(key,"media-clip") && cu_media_can_clip(){
        cu_set("media_error","");return cu_command("media_clip");
    }
    if h_equal(action,"media_clip_cancel") && h_equal(key,"media-clip-cancel") && cu_n("media_clip_seconds"){
        return cu_command("media_clip_cancel");
    }
    if h_equal(action,"media_cancel"){cu_int("media_forget",0);return none;}
    let row=cu_media_row(id);if !row{return none;}
    let host=cj_text(row,"host");
    if h_equal(action,"media_forget") && h_equal(key,cu_k("media-forget-",id)){
        cu_int("media_forget",id);return none;
    }
    if h_equal(action,"media_remove") && h_equal(key,cu_k("media-remove-",id)) && id==cu_n("media_forget"){
        cu_media_reset();let remove=cu_command("media_remove");j_set(remove,"host",j_string(host));j_set(remove,"id",j_int(id));return remove;
    }
    let audio=h_equal(action,"media_audio");let prefix="media-video-";let track="v";
    if audio{prefix="media-audio-";track="a";}
    if (!audio && !h_equal(action,"media_video")) || !h_equal(key,cu_k(prefix,id)) || !h_has(cj_text(row,"tracks"),track){return none;}
    let selected=id;if cu_n(action)==id{selected=0;}
    cu_int(action,selected);cu_int(m_cat(action,"_live"),0);cu_int("media_forget",0);cu_set("media_error","");
    let command=cu_command(action);j_set(command,"id",j_int(id));j_set(command,"selected",j_int(selected));
    j_set(command,"host",j_string(host));j_set(command,"source",j_get(row,"id"));return command;
}
fn cu_media_can_clip(){
    let video=cu_n("media_video");let audio=cu_n("media_audio");
    return cu_desktop() && cu_n("media_clip_available") && !cu_n("media_clip_seconds") &&
        (video || audio) && (!video || cu_n("media_video_live")) && (!audio || cu_n("media_audio_live"));
}
fn cu_media_clip_description(){
    if cu_n("media_video"){
        if cu_n("media_audio"){return "Video and sound · 5 seconds";}
        return "Video only · 5 seconds";
    }
    return "Sound only · 5 seconds";
}
fn cu_media_clip_status(){
    let n=cu_n("media_clip_seconds");if n<0{return "Preparing clip…";}
    return m_cat("Recording · ",m_cat(m_int(n),"s left"));
}
fn cu_media_note(){
    if cu_n("media_clip_available"){return "Clips are saved in your workspace and attached to your draft.";}
    return "Live only  ·  Feeds stay out of chat history";
}
fn cu_media_height(){
    let width=cu_n("viewport_width");if cu_desktop() || aw_attached(){width=mini_panel_width();}
    if width<=0{width=392;}let n=(width-32)*9/16;
    let limit=540;
    if aw_inline() || aw_float(){
        // Leave the live status, stop and takeover controls in reach even
        // on a short, wide panel. Both renderers letterbox the video.
        limit=aw_height()-138;
        if cu_n("box_running") && j_count(cu_a("box_slots"))>1{limit=limit-64;}
        if aw_float(){limit=limit-36;}
        if cu_n("media_audio"){limit=limit-32;}
    }
    return aw_limit(n,120,aw_limit(limit,120,540));
}
fn cu_media_toggle(active,audio){
    if audio{if active{return "Mute";}return "Listen";}
    if active{return "Hide";}return "Watch";
}
fn cu_media_bg(active){if active{return "#c5e3ae";}return "#25333b";}
fn cu_media_ink(active){if active{return "#102116";}return "#daeaed";}
fn cu_media_status(live){if live{return "Live";}return "Connecting…";}
fn cu_media_next(id){return id==1 || !h_equal(cj_text(cu_media_row(id-1),"host"),cj_text(cu_media_row(id),"host"));}
view cu_media_icon(name){
    row(name,width:23,height:17,radius:5,border_width:2,border_color:"#92d0ef",align:"center"){
        column(cu_key(name,"-dot"),width:6,height:6,background:"#92d0ef",radius:3);
    }
}
view cu_media_playing(id,label,live){
    let name=cj_text(cu_media_row(id),"label");
    let spoken=m_cat(label,m_cat(" · ",m_cat(name,m_cat(" · ",cu_media_status(live)))));
    row(cu_key("media-now-",label),description:spoken,gap:9,min_height:30){
        text(cu_key("media-role-",label),text:label,size:12,color:"#a7b9bf",width:46);
        text(cu_key("media-title-",label),text:name,weight:1,max_lines:1,font:"medium",size:14,color:"#edf2ed");
        text(cu_key("media-status-",label),text:cu_media_status(live),size:13,color:"#c5e3ae");
    }
}
view cu_media_source(row,id){
    let video=cu_n("media_video")==id;let audio=cu_n("media_audio")==id;
    let tracks=cj_text(row,"tracks");let name=cj_text(row,"label");
    column(cu_k("media-item-",id)){
        if cu_media_next(id){
            row(cu_k("media-group-",id),gap:8,min_height:42){
                text(cu_k("media-host-",id),text:cj_text(row,"host"),weight:1,size:13,color:"#9db0b8");
                button(cu_k("media-forget-",id),text:"Forget",description:m_cat("Forget ",cj_text(row,"host")),action:"media_forget",action_id:id,min_height:48,padding_x:5,size:13,color:"#adc0c6");
            }
            if cu_n("media_forget")==id{
                column(cu_k("media-confirm-",id),gap:6,padding:12,background:"#26323a",radius:12){
                    text(cu_k("media-confirm-text-",id),text:"Remove all feeds from this device and stop playback?",size:14,color:"#edf2ed");
                    row(cu_k("media-confirm-actions-",id),gap:8){
                        button(cu_k("media-cancel-",id),text:"Cancel",action:"media_cancel",min_height:48,weight:1,align:"center",color:"#c8d3d5",size:14);
                        button(cu_k("media-remove-",id),text:"Forget feeds",action:"media_remove",action_id:id,min_height:48,weight:1,align:"center",color:"#ffb0ac",size:14);
                    }
                }
            }
        }
        row(cu_k("media-row-",id),gap:7,padding_y:6,min_height:58){
            text(cu_k("media-name-",id),text:name,weight:1,max_lines:2,size:15,color:"#edf2ed");
            if h_has(tracks,"v"){
                button(cu_k("media-video-",id),text:cu_media_toggle(video,0),description:m_cat(m_cat(cu_media_toggle(video,0)," "),name),action:"media_video",action_id:id,width:72,min_height:48,align:"center",size:14,radius:12,color:cu_media_ink(video),background:cu_media_bg(video));
            }
            if h_has(tracks,"a"){
                button(cu_k("media-audio-",id),text:cu_media_toggle(audio,1),description:m_cat(m_cat(cu_media_toggle(audio,1)," "),name),action:"media_audio",action_id:id,width:72,min_height:48,align:"center",size:14,radius:12,color:cu_media_ink(audio),background:cu_media_bg(audio));
            }
        }
        column(cu_k("media-line-",id),height:1,background:"#2a363e");
    }
}
view cu_media_screen(){
    let rows=cu_a("media_sources");let video=cu_n("media_video");let audio=cu_n("media_audio");
    column("media-content",padding:16,gap:12){
        if video{
            image("media-surface",source:cu_k("resource:collie/stream/",video),description:"Live video",height:cu_media_height(),width:-1,background:"#080f13");
        }
        if video || audio{
            column("media-playing",gap:2){
                if video{use cu_media_playing(video,"Video",cu_n("media_video_live"));}
                if audio{use cu_media_playing(audio,"Audio",cu_n("media_audio_live"));}
            }
        }
        if cu_n("media_clip_seconds"){
            row("media-capturing",gap:10){
                text("media-capture-status",text:cu_media_clip_status(),size:14,color:"#ffb0ac",weight:1);
                button("media-clip-cancel",text:"Cancel",action:"media_clip_cancel",min_height:48,padding_x:14,size:14,color:"#edf2ed",radius:12,background:"#29343a");
            }
        }
        if cu_media_can_clip(){
            row("media-share",gap:10){
                text("media-clip-detail",text:cu_media_clip_description(),size:13,color:"#a5b6bd",weight:1);
                button("media-clip",text:"Attach 5s",description:"Record the next five seconds and attach to draft",action:"media_clip",min_height:48,padding_x:14,size:14,color:"#c5e3ae",background:"#22382c",radius:12);
            }
        }
        if h_len(cu_s("media_error")){text("media-failure",text:cu_s("media_error"),size:14,color:"#ffb0ac");}
        if j_count(rows){
            row("media-sources-heading",gap:10){
                text("media-sources-title",text:"Sources",font:"medium",size:17,color:"#edf2ed",weight:1);
                button("media-pair",text:"＋  Pair device",action:"media_pair",size:14,color:"#c5e3ae",min_height:48,padding_x:5);
            }
            column("media-sources"){
                each i in cu_indices(rows,0,64){use cu_media_source(j_at(rows,i),i+1);}
            }
            text("media-hint",text:"Choose video and sound separately, even from different devices. Closing Streams stops playback.",size:13,line_height:4,color:"#a5b6bd");
        }else{
            column("media-start",padding:18,gap:14,radius:18,background:"#1d2931"){
                use cu_media_icon("media-empty-icon");
                text("media-start-title",text:"Connect a live feed",font:"medium",size:20,color:"#edf2ed");
                text("media-intro",text:"Watch a desktop, webcam or security camera. Listen to system audio or a microphone from the same device or another one.",size:15,line_height:4,color:"#bacacf");
                text("media-setup",text:"Import the viewer.colliestream file from a computer running collie-stream serve.",size:14,line_height:4,color:"#b1c2c9");
                button("media-pair",text:"Pair device",action:"media_pair",align:"center",min_height:48,color:"#10151a",background:"#c5e3ae",radius:12,size:15);
            }
        }
        text("media-local",text:cu_media_note(),size:12,align:"center",color:"#98adb6");
    }
}
