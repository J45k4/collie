// An explicit user gesture copies the next five seconds from already playing
// tracks. No device is opened or reselected. Raw buffers live only in memfds.
global cd_sound_worker=0;
global cd_sound_available=0;
global cd_sound_failed=0;
global cd_sound_id=0;
global cd_sound_chat=0;
global cd_clip_available=0;
global cd_clip_active=0;
global cd_clip_start=0;
global cd_clip_seconds=0;
global cd_clip_video=-1;
global cd_clip_audio=-1;
global cd_clip_samples=0;
global cd_clip_serial=0;
global cd_clip_worker=0;
global cd_clip_session=0;
global cd_clip_project=0;
fn cd_sound_stop(){
    if cd_sound_worker{sh_process_close(cd_sound_worker);cd_sound_worker=0;cd_media_changed=1;}
    return 0;
}
fn cd_sound_visible(state){
    if !h_len(cu_audio_id(state)){cd_sound_failed=0;}
    if cd_sound_worker && (!h_equal(cd_sound_id,cu_audio_id(state)) || !h_equal(cd_sound_chat,cj_text(state,"session_id"))){
        cd_sound_stop();
    }
    return 0;
}
fn cd_sound_toggle(){
    if cd_sound_worker{return cd_sound_stop();}
    let id=cu_audio_id(cu_state);let chat=cu_s("session_id");
    if !cd_sound_available || h_len(id)!=64 || !sh_valid(id,64) || !sh_valid(chat,80){return 0;}
    h_copy(cd_sound_id,id,65);h_copy(cd_sound_chat,chat,h_len(chat)+1);
    let root=h_join(h_join(h_dir(cd_media_file),"sessions"),chat);
    let path=h_join(h_join(root,"audio"),h_cat(id,".wav"));
    cd_sound_failed=0;cd_media_changed=1;
    cd_sound_worker=sh_process(h_args("paplay",path,0,0,0,0),"",0,-1,-1);return 1;
}
fn cd_clip_init(){
    let play=h_executable("paplay");cd_sound_available=h_has(play,"/") && syscall(21,play,1,0,0,0,0)==0;
    cd_sound_id=h_zero(h_take(65),65);cd_sound_chat=h_zero(h_take(81),81);
    let ff=h_executable("ffmpeg");cd_clip_available=h_has(ff,"/") && syscall(21,ff,1,0,0,0,0)==0;
    cd_clip_session=h_zero(h_take(129),129);cd_clip_project=h_zero(h_take(129),129);return 1;
}
fn cd_clip_facts(data){
    sh_b(data,"sample_available",cd_sound_available);sh_b(data,"sample_playing",cd_sound_worker!=0);
    if cd_sound_failed{sh_s(data,"sample_error","Could not play audio on this device.");}else{sh_s(data,"sample_error","");}
    sh_b(data,"media_clip_available",cd_clip_available);
    sh_n(data,"media_clip_seconds",cd_clip_seconds);return 0;
}
fn cd_clip_cancel(){
    if !cd_clip_active{return 0;}
    let audio=load64(cd_media_record+56);if audio{store64(audio+16,0);}
    if cd_clip_worker{sh_process_close(cd_clip_worker);cd_clip_worker=0;}
    if cd_clip_video>=0{h_close(cd_clip_video);cd_clip_video=-1;}
    if cd_clip_audio>=0{h_close(cd_clip_audio);cd_clip_audio=-1;}
    cd_clip_active=0;cd_clip_seconds=0;cd_clip_samples=0;cd_media_changed=1;return 0;
}
fn cd_clip_error(text){cd_clip_cancel();return cd_media_fail(text);}
fn cd_clip_begin(){
    if !cd_clip_available || cd_clip_active{return 0;}
    let video=load64(cd_media_record);let audio=load64(cd_media_record+48);
    if (!video && !audio) || (video && !load64(cd_media_record+24)) || (audio && !load64(cd_media_record+72)){
        return cd_media_fail("Wait for the selected feeds to go live.");
    }
    let session=cu_s("session_id");let project=cu_s("project_id");
    if !h_len(session) || h_len(session)>128 || h_len(project)>128 || j_count(cu_a("attachments"))>=4{
        return cd_media_fail("Open a chat with room for an attachment.");
    }
    h_copy(cd_clip_session,session,h_len(session)+1);h_copy(cd_clip_project,project,h_len(project)+1);
    cd_clip_active=1;cd_clip_start=gui_ticks();cd_clip_seconds=5;cd_clip_serial=cd_clip_serial+1;
    if video{
        cd_clip_video=syscall(319,"Collie video clip",1,0,0,0,0);
        if cd_clip_video<3{return cd_clip_error("Cannot allocate the video clip.");}
    }
    if audio{
        cd_clip_audio=syscall(319,"Collie audio clip",1,0,0,0,0);
        if cd_clip_audio<3{return cd_clip_error("Cannot allocate the audio clip.");}
        store64(load64(cd_media_record+56)+16,cd_clip_serial);
    }
    cd_media_changed=1;return 1;
}
fn cd_clip_input(args,fd,format,first,value,second,rate){
    syscall(8,fd,0,0,0,0,0);
    h_add(args,"-f");h_add(args,format);h_add(args,first);h_add(args,value);h_add(args,second);h_add(args,rate);
    h_add(args,"-fd");h_add(args,h_int(fd));h_add(args,"-i");h_add(args,"fd:");return 0;
}
fn cd_clip_encode(){
    let args=h_args("ffmpeg","-v","error","-nostdin","-nostats","-hide_banner");
    if cd_clip_video>=0{
        h_add(args,"-pixel_format");h_add(args,"rgba");
        cd_clip_input(args,cd_clip_video,"rawvideo","-video_size","960x540","-framerate","2");
    }
    if cd_clip_audio>=0{cd_clip_input(args,cd_clip_audio,"s16le","-ar","16000","-ac","1");}
    if cd_clip_video>=0{
        h_add(args,"-c:v");h_add(args,"libx264");h_add(args,"-threads");h_add(args,"2");
        h_add(args,"-preset");h_add(args,"veryfast");h_add(args,"-crf");h_add(args,"19");
        // At two frames per second, two reordered B-frames shift the
        // fragmented MP4 by a full second against the independent audio.
        h_add(args,"-bf");h_add(args,"0");
        h_add(args,"-pix_fmt");h_add(args,"yuv420p");
    }
    if cd_clip_audio>=0{h_add(args,"-c:a");h_add(args,"aac");h_add(args,"-b:a");h_add(args,"64k");}
    h_add(args,"-movflags");h_add(args,"+frag_keyframe+empty_moov+default_base_moof");
    h_add(args,"-f");h_add(args,"mp4");h_add(args,"pipe:1");
    let first=cd_clip_video;let second=cd_clip_audio;if first<0{first=second;second=-1;}
    cd_clip_worker=sh_process(args,"",0,first,second);
    cd_clip_seconds=-1;cd_media_changed=1;return 1;
}
fn cd_clip_finish(){
    let proc=load64(cd_clip_worker);let n=h_size(load64(proc+16));
    if h_status(proc) || n<32 || n>3145728 || cd_queued-cd_sent>3145728{
        return cd_clip_error("Could not encode the clip. Check FFmpeg and available memory.");
    }
    // Only the finished clip enters the normal private attachment flow. No
    // pairing, device address or endpoint information goes to the service.
    let command=sh_s(j_object(),"kind","attach_stream");
    sh_s(command,"chat_session",cd_clip_session);sh_s(command,"project_id",cd_clip_project);
    sh_b(command,"video",cd_clip_video>=0);sh_b(command,"audio",cd_clip_audio>=0);
    sh_s(command,"content",sh_base64(h_out(proc),n));cd_send(command);cd_clip_cancel();return 1;
}
fn cd_clip_tick(){
    let elapsed=gui_ticks()-cd_clip_start;
    if cd_clip_worker{
        if sh_process_pump(cd_clip_worker){return cd_clip_finish();}
        if elapsed>14000{return cd_clip_error("Encoding the clip timed out.");}
        return 0;
    }
    let remain=5-elapsed/1000;if remain<1{remain=1;}
    if remain!=cd_clip_seconds{cd_clip_seconds=remain;cd_media_changed=1;}
    if elapsed>6400{return cd_clip_error("The feed stalled. No clip was attached.");}
    if cd_clip_video>=0 && cd_clip_samples<10 && elapsed>=cd_clip_samples*500{
        let shared=load64(cd_media_record+8);let frame=load64(shared+8);
        if !frame || elapsed-cd_clip_samples*500>500{return cd_clip_error("Video interrupted. No clip was attached.");}
        let rgba=shared+64+((frame-1)%2)*2073600;
        if h_write(cd_clip_video,rgba,2073600)!=2073600{return cd_clip_error("Could not capture video.");}
        cd_clip_samples=cd_clip_samples+1;
    }
    if elapsed<5000{return 0;}
    if cd_clip_audio>=0{
        let audio=load64(cd_media_record+56);if load64(audio+24)!=cd_clip_serial{return 0;}
        if h_write(cd_clip_audio,audio+64,160000)!=160000{return cd_clip_error("Could not capture audio.");}
        store64(audio+16,0);
    }
    return cd_clip_encode();
}
