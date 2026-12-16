// Synthetic MP4, independent stream clips and local preview. The optional
// --pulse-container path sends sound only to a private null device.
import "lib/qa-streams.flex";
import "lib/qa-pulse.flex";
global mt_movie=0;
global mt_audio=0;

fn mt_session(name,read){
    qa_data=qa_dir(name);qa_extra=h_vec();qa_select("main");j_save(qa_fixture,j_array());
    let saved=c_json("{\"navigation\":{\"page\":\"chat\",\"draft\":\"Inspect the clip\"},\"permissions\":{}}");
    if read>=0{qa_flag(j_get(saved,"permissions"),"files_read",read);}
    return qa_session("main",saved);
}
fn mt_make(){
    mt_movie=qa_path("scene.mp4");
    let args=h_args("ffmpeg","-v","error","-f","lavfi","-i");h_add(args,"testsrc2=size=480x270:rate=15:d=6");
    qa_append(args,h_args("-f","lavfi","-i","sine=frequency=440:sample_rate=16000:d=6","-threads","2"));
    qa_append(args,h_args("-c:v","libx264","-pix_fmt","yuv420p","-c:a","aac"));
    h_add(args,mt_movie);h_ok(args);
}
fn mt_preview(){
    let root=mt_session("preview",0);qa_copy(mt_movie,h_join(root,"files/scene.mp4"));
    let file=h_join(root,"session.json");let saved=qa_load(file);
    let clip=c_json("{\"type\":\"video\",\"path\":\"scene.mp4\",\"name\":\"scene.mp4\",\"duration_ms\":5000}");
    qa_num(clip,"file_bytes",qa_size(mt_movie));j_set(saved,"pending_attachments",qa_one(clip));j_save(file,saved);
    qa_click_id(270,"attachment-0","preview",1);
    if mt_audio{qa_click(1300,"preview-sound","media_listen");}
    let events=qa_events;qa_replay("preview",-1980);
    h_assert(qa_is(qa_state,"page","preview"),"Attachment preview did not open");
    let preview=j_need(qa_state,"preview");
    h_assert(j_count(j_need(preview,"frames"))==6 && j_n(j_need(preview,"audio"),"duration_ms")==5000,"Unexpected preview sampling");
    if mt_audio{h_assert(cj_int(qa_state,"sample_playing") && !h_len(cj_text(qa_state,"sample_error")),"Playback unavailable");}
    let key="preview-view-first-sample-1";h_assert(qa_w(key)>70,"Missing preview tile");
    qa_events=events;qa_press(2050,key);j_save(file,saved);qa_replay("zoom",-2450);
    h_assert(j_n(j_need(qa_state,"preview"),"at_ms")==833 && !cj_int(qa_state,"sample_playing"),"Wrong zoom frame");
    qa_events=events;qa_click(2320,"preview-close","back");j_save(file,saved);qa_replay("return",-2660);
    h_assert(qa_is(qa_state,"page","preview") && qa_is(j_get(qa_state,"preview"),"type","video"),"Preview return failed");
    h_assert(!j_count(cj_array(qa_load(file),"messages")),"Preview sent a message");
    qa_pass("Local preview, measured thumbnail click, zoom and return");
}
fn mt_word(p){return load8(p)+256*load8(p+1);}
fn mt_wav(root,part,ms){
    let path=h_join(h_join(root,"audio"),h_cat(j_s(part,"audio_id"),".wav"));qa_private(path);
    let data=h_read(path);let size=h_file_size;
    h_assert(j_n(part,"duration_ms")==ms && size>=44 && h_bytes(data,"RIFF",4) && h_bytes(data+8,"WAVE",4),"Expected a private WAV file");
    let at=12;let fmt=0;let samples=0;
    while at+8<=size{
        let n=load64(data+at+4)&0xffffffff;h_assert(n<=size-at-8,"Truncated WAV chunk");
        if h_bytes(data+at,"fmt ",4){
            fmt=n>=16 && mt_word(data+at+8)==1 && mt_word(data+at+10)==1 && (load64(data+at+12)&0xffffffff)==16000 && mt_word(data+at+22)==16;
        }
        if h_bytes(data+at,"data",4){samples=n;}
        at=at+8+n+(n&1);
    }
    h_assert(fmt && samples==ms*32,"Expected mono 16 kHz 16-bit PCM for the requested interval");
}
fn mt_guest(denied){
    let name="guest";if denied{name="denied";}
    let root=mt_session(name,!denied);let files=h_join(root,"files");
    qa_copy(mt_movie,h_join(files,"scene.mp4"));h_save(h_join(files,"bad"),"not media");
    h_assert(!syscall(88,mt_movie,h_join(files,"link.mp4"),0,0,0,0) && !syscall(133,h_join(files,"fifo"),0x1180,0,0,0,0),"Cannot create media fixtures");
    let code="fn main(){\n        if view_video(\"../scene.mp4\",0,2000,2){return 1;}\n        if view_video(\"link.mp4\",0,2000,2){return 2;}\n        if listen_audio(\"fifo\",0,2000){return 3;}\n        if view_video(\"scene.mp4\",0,2000,7){return 4;}\n        if listen_audio(\"scene.mp4\",-1,5000){return 5;}\n        if listen_audio(\"scene.mp4\",0,10001){return 6;}\n        if view_video(\"bad\",0,250,1){return 7;}\n        if !view_video(\"scene.mp4\",500,4000,4){return 8;}\n        if !listen_audio(\"scene.mp4\",1000,2500){return 9;}\n        return 0;}";
    if denied{code="fn main(){if listen_audio(\"scene.mp4\",0,1000){return 1;}if view_video(\"scene.mp4\",0,1000,1){return 2;}return 0;}";}
    let fixtures=qa_one(qa_done(qa_tool(code,"media")));j_push(fixtures,qa_done(qa_message("Done")));j_save(qa_fixture,fixtures);
    qa_click(180,"composer-send","send");qa_replay(name,-2950);
    let text=h_read(h_join(root,"session.json"));
    h_assert(!h_has(text,"base64,") && !h_has(text,"data:audio") && !h_has(text,"data:image"),"Raw media persisted in session");
    let result=qa_last(qa_result(j_need(c_json(text),"messages")));
    h_assert(j_n(result,"exit_code")==0,j_dump(result));let views=cj_array(result,"views");
    if denied{
        let audio=h_join(root,"audio");let pics=h_join(root,"images");
        h_assert(!j_count(views) && (!h_isdir(audio) || !h_count(h_entries(audio))) && (!h_isdir(pics) || !h_count(h_entries(pics))),"Denied media persisted");
        return qa_pass("Denied file access reveals no sound or pictures");
    }
    h_assert(j_count(views)==2,"Missing video and audio observations");let video=j_at(views,0);let frames=j_need(video,"frames");
    h_assert(j_count(frames)==4,"Unexpected number of sampled frames");let i=0;
    while i<4{
        let frame=j_at(frames,i);let id=j_s(frame,"image_id");let path=h_join(h_join(root,"images"),h_cat(id,".jpg"));
        h_assert(j_n(frame,"at_ms")==500+i*1000 && qa_find(frames,"image_id",id)==frame && qa_size(path)==j_n(frame,"bytes"),"Invalid sampled frame");
        qa_private(path);i=i+1;
    }
    mt_wav(root,j_need(video,"audio"),4000);mt_wav(root,j_at(views,1),2500);
    qa_pass("VM media ranges, soundtrack, FIFO, symlink, invalid intervals and decode failures");
}
fn mt_time(text){
    let i=0;if load8(text)==45{i=1;}
    let value=0;while load8(text+i)>=48 && load8(text+i)<=57{value=value*10+load8(text+i)-48;i=i+1;}
    let unit=1000000;if load8(text+i)==46{
        i=i+1;while load8(text+i)>=48 && load8(text+i)<=57{
            if unit>1{unit=unit/10;value=value*10+load8(text+i)-48;}i=i+1;
        }
    }
    h_assert(!load8(text+i),"Invalid clip timestamp");if load8(text)==45{return -value*unit;}return value*unit;
}
fn mt_streams(path,tracks){
    let args=h_args("ffprobe","-v","error","-show_streams","-of","json");h_add(args,path);
    let rows=j_need(c_json(h_out(h_ok(args))),"streams");let i=0;
    h_assert(j_count(rows)==h_len(tracks),"Unexpected stream count");
    while i<j_count(rows){
        let s=j_at(rows,i);let at=mt_time(j_s(s,"start_time"));let length=mt_time(j_s(s,"duration"));
        h_assert(at>-80000 && at<80000 && length>4850000 && length<5200000,"Clip is out of sync");
        i=i+1;
    }
    if h_has(tracks,"v"){
        h_assert(qa_find(rows,"codec_type","video"),"Missing video");
        args=h_args("ffmpeg","-v","error","-i",path,"-an");
        qa_append(args,h_args("-vf","scale=96:54","-pix_fmt","gray","-f","rawvideo"));h_add(args,"-");
        let p=h_ok(args);let raw=h_out(p);let size=h_size(load64(p+16));
        h_assert(size==51840,"Expected 10 clip frames");let hashes=j_object();i=0;
        while i<10{qa_flag(hashes,h_sha_bytes(raw+5184*i,5184),1);i=i+1;}
        i=0;while i<size && load8(raw+i)<=160{i=i+1;}
        h_assert(i<size && h_count(j_value(hashes))>=8,"Frozen or blank clip");
    }
    if h_has(tracks,"a"){
        h_assert(qa_find(rows,"codec_type","audio"),"Missing audio");
        args=h_args("ffmpeg","-v","error","-i",path,"-vn");
        qa_append(args,h_args("-f","s16le","-ac","1","-ar","16000"));h_add(args,"-");
        let p=h_ok(args);let data=h_out(p);h_assert(h_size(load64(p+16))>=128000,"Short soundtrack");
        let changes=0;let peak=0;i=32000;while i<127998{
            let x=qp_sample(data+i);if x>peak{peak=x;}if x<0 && qp_sample(data+i+2)>=0{changes=changes+1;}
            i=i+2;
        }
        h_assert(changes>1260 && changes<1380 && peak>500,"Not the selected test tone");
    }
}
fn mt_clip(pairing,tracks,key,action,id){
    let label=h_cat("clip-",tracks);if key{label=key;}
    let root=mt_session(label,-1);qa_pair(qa_extra,"--stream-profile",pairing);qs_open();
    if h_has(tracks,"v"){qs_select(430,"video",1);}
    if h_has(tracks,"a"){h_assert(mt_audio,"No private sink");qs_select(650,"audio",1);}
    qa_click(2050,"media-clip","media_clip");let ms=8750;
    if key{qa_click_id(2790,key,action,id);ms=3550;}
    qa_replay(label,-ms);
    let saved=qa_load(h_join(root,"session.json"));let attached=cj_array(saved,"pending_attachments");let files=h_join(root,"files");
    h_assert(qa_is(qa_state,"draft","Inspect the clip") && !j_count(cj_array(saved,"messages")) && !cj_int(qa_state,"media_clip_seconds"),"Capture changed the chat");
    if key{
        h_assert(!j_count(attached) && !h_count(h_entries(files)),"Cancelled capture left a file");
        return qa_pass(h_cat("Capture cancellation via ",action));
    }
    h_assert(j_count(attached)==1,"No draft attachment");let clip=j_at(attached,0);
    let kind="audio";if h_has(tracks,"v"){kind="video";}
    h_assert(qa_is(clip,"type",kind) && cj_int(clip,"has_audio")==h_has(tracks,"a") && j_n(clip,"duration_ms")==5000,"Unexpected draft metadata");
    let path=h_join(files,j_s(clip,"path"));h_assert(qa_size(path)==j_n(clip,"bytes"),"Wrong clip size");qa_private(path);
    mt_streams(path,tracks);qa_pass(h_cat("Five-second draft clip with selected tracks ",tracks));
}
fn main(argc,argv){
    qa_gui(argc,argv,1200,800);
    if qa_arg("--pulse-container"){h_env=argv+(argc+1)*8;qa_headless();mt_audio=qp_start();}
    mt_make();mt_preview();mt_guest(0);mt_guest(1);
    if !qa_arg("--views-only"){
        let folder=qa_path("publisher");let pairing=qs_init(folder,qa_port());let p=qs_serve(folder);
        if mt_audio{mt_clip(pairing,"va",0,0,0);mt_clip(pairing,"a",0,0,0);}
        mt_clip(pairing,"v",0,0,0);
        mt_clip(pairing,"v","media-clip-cancel","media_clip_cancel",0);
        mt_clip(pairing,"v","media-stop","media_stop",0);
        mt_clip(pairing,"v","mini-close","mini_close",0);
        mt_clip(pairing,"v","media-video-1","media_video",1);
        qs_stop(p);
    }
    qp_stop();return 0;
}
