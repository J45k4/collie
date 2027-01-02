// Playback only. The guest supplies 48 kHz stereo signed 16-bit samples.
// Bound the guest's cursor before addressing the ring and skip stale sound.
global box_player=0;
global box_played=0;
fn box_can_play(){
    return bx_proc(bx_current()) && bx_src(bx_current()) && load64(bx_src(bx_current())+32)==1 && h_exists("/usr/bin/pacat");
}
fn box_silence(){
    if box_player{sh_process_close(box_player);box_player=0;}
    box_played=0;return 0;
}
fn box_sound(){
    if !box_connected(){return 0;}
    if box_player{box_silence();return box_status("");}
    if !box_can_play(){return box_status("Desktop sound is unavailable.");}
    let cursor=load64(bx_src(bx_current())+24);if cursor<0 || cursor>1073741824{return box_status("Invalid desktop audio position.");}
    let args=h_args("/usr/bin/pacat","--playback","--raw","--format=s16le","--rate=48000","--channels=2");
    h_add(args,"--client-name=Collie");h_add(args,"--latency-msec=80");h_add(args,"--process-time-msec=20");
    box_player=sh_process(args,0,"/",-1,-1);box_played=cursor& -4;
    return box_status("");
}
fn box_play(){
    if !box_player{return 0;}
    let written=load64(bx_src(bx_current())+24);
    if !load64(bx_src(bx_current())+32) || written<0 || written>1073741824 || written<box_played || sh_process_pump(box_player){
        box_silence();if box_owned(){box_status("Sound disconnected. Video is still live.");}return 0;
    }
    written=written& -4;
    if written-box_played>19200{box_played=written-7680;}
    let fd=load64(load64(box_player)+32);
    while box_played<written{
        let at=box_played&65535;let n=written-box_played;
        if n>4096{n=4096;}if n>65536-at{n=65536-at;}
        let sent=syscall(1,fd,bx_src(bx_current())+BOX_VIDEO_BYTES+at,n,0,0,0);
        if sent<=0{return 0;}box_played=box_played+sent;
    }
    return 0;
}
