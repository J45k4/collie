// Two fixed 960 x 540 RGBA slots (540 x 960 for Android) and a 64-byte header. The sender cannot
// truncate the backing file while the receiver is reading a frame.
// The guest mapping adds a stereo PCM ring after both frames. Frame number
// and acknowledgment occupy 0..15, result at 16, audio cursor/status at 24/32.
// In the native viewer mapping only, 16 identifies the active display generation.
// Offset 40 revokes queued inputs up to that sequence number during takeover.
// Offset 48 marks the first guest frame ready for a chat-started Firefox.
// Android result 2 declines a stale input. Sequence numbers are positive
// for scripts, zero for passive previews and negative for manual control.
global BOX_VIDEO_BYTES=4147264;
global BOX_GUEST_BYTES=4212800;
fn box_buffer(bytes){
    let fd=syscall(319,"Collie container display",3,0,0,0,0);
    if fd<3{return -1;}
    if syscall(77,fd,bytes,0,0,0,0) || syscall(72,fd,1033,7,0,0,0){h_close(fd);return -1;}
    return fd;
}
fn box_map(fd,bytes){
    let st=h_zero(h_take(144),144);
    if fd<3 || syscall(5,fd,st,0,0,0,0) || load64(st+48)!=bytes || syscall(72,fd,1034,0,0,0,0)!=7{return 0;}
    let p=syscall(9,0,bytes,3,1,fd,0);if p<=0{return 0;}return p;
}
fn box_pixels(p,frame){return p+64+((frame-1)&1)*2073600;}
fn box_discard_through(shared,seq){store64(shared+40,seq);return 0;}
fn box_discarded(shared,cmd){
    let seq=load64(cmd);if seq<0{seq=-seq;}
    return seq>0 && seq<=load64(shared+40);
}
