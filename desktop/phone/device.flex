// Desktop-only bridge. The chat VM has no access to the ADB connection.
// The selected endpoint fixes the scope before the first frame.
import "link.flex";
import "observe.flex";
import "../../flexscript/libs/image.flex";
import "../container/frame.flex";
global phone_captured_at=0;
fn phone_display(shared,ctx,copy,raw,n){
    let image=image_decode(ctx,raw,n);if !image{return 0;}
    let good=image_width(image)==540 && image_height(image)==960 && image_stride(image)==2160;
    if good{
        let seq=load64(shared)+1;
        ffi_call(copy,box_pixels(shared,seq),image_pixels(image),2073600,0,0,0);
        store64(shared,seq);
    }
    image_free(image);return good;
}
// The last view delivered to a script is separate from the rolling viewer.
// Passive refreshes and manual input never advance the script's reference.
fn phone_capture(fd,packet,raw,shared,ctx,copy){
    let size=phone_exchange(fd,packet,raw);
    phone_captured_at=net_now();
    if size<0 || !phone_display(shared,ctx,copy,raw,size){return 0;}
    return box_pixels(shared,load64(shared));
}
fn phone_wait_view(fd,cmd,raw,shared,ctx,copy,poll,watch,reference){
    let until=net_now()+load64(cmd+16);let early=load64(cmd+24)==1 && reference;
    if early{phone_watch_begin(watch,reference);}
    // Timing is local. Send ordinary views on the existing Android socket.
    store64(cmd+16,0);store64(cmd+24,0);
    while !box_discarded(shared,cmd){
        let now=net_now();let remaining=until-now;let delay=remaining;
        if early{delay=phone_probe_in(watch,remaining,now-phone_captured_at);}
        let due=now+delay;
        // Stop closes stdin. Takeover revokes a queued or in-flight wait.
        while delay>0 && !box_discarded(shared,cmd){
            if delay>40{delay=40;}
            store64(poll,0);let r=syscall(7,poll,1,delay,0,0,0);
            if r && r!= -4{return 0;}
            delay=due-net_now();
        }
        if box_discarded(shared,cmd){return -1;}
        let frame=phone_capture(fd,cmd,raw,shared,ctx,copy);
        if !frame{return 0;}
        if box_discarded(shared,cmd){return -1;}
        now=net_now();
        if !early || due>=until || now>=until || phone_watch_frame(watch,frame,now){return frame;}
    }
    return -1;
}
fn phone_gesture_changed(cmd,reference,fresh){
    let op=load64(cmd+8);let a=load64(cmd+16);let b=load64(cmd+24);
    if op==2{return phone_stale(reference,fresh,a,b);}
    if op==8{return phone_touch_stale(reference,fresh,a>>10,a&1023,b>>10,b&1023);}
    return phone_stale(reference,fresh,-1,0);
}
fn phone_loop(fd,shared,device){
    let ctx=image_context();let copy=ffi_symbol(ffi_open("libc.so.6"),"memcpy");
    if !ctx || !copy{return 1;}
    let raw=h_take(524288);let buf=h_take(544);let refresh=h_zero(h_take(544),544);store64(refresh+8,6);
    let watch=phone_watch();let saved=h_take(2073600);let seen=0;
    let poll=h_take(8);let next=0;let mark=h_mark();
    while 1{
        h_reset(mark);
        let wait=next-net_now();if wait<0{wait=0;}
        store64(poll,1<<32);let ready=syscall(7,poll,1,wait,0,0,0);
        if ready== -4{ready=0;}
        if ready<0 || (load64(poll)>>48&24){return 0;}
        let cmd=refresh;
        if ready>0{
            let used=0;while used<544{
                let n=syscall(0,0,buf+used,544-used,0,0,0);
                if n<=0{return 0;}used=used+n;
            }
            cmd=buf;
        }
        let seq=load64(cmd);let op=load64(cmd+8);
        if !phone_valid(device,op,load64(cmd+16),load64(cmd+24),load8(cmd+32)!=0){return 1;}
        let reference=0;if seen>load64(shared+40){reference=saved;}
        let status=1;
        if op==6{
            let frame=phone_wait_view(fd,cmd,raw,shared,ctx,copy,poll,watch,reference);
            if !frame{return 1;}
            if frame>0 && seq>0 && !box_discarded(shared,cmd){
                ffi_call(copy,saved,frame,2073600,0,0,0);seen=seq;
            }
            next=net_now()+480;
        }else if !box_discarded(shared,cmd){
            // A cancelled or superseded view must not grant control on
            // handoff, even if Android finished its capture in the meantime.
            if device && seq>0 && !reference{status=2;}
            if seq>0 && (op==2 || op==3 || op==8){
                // Refresh with a passive packet. Never retry a rejected input.
                if !reference{status=2;}
                else{
                    let fresh=phone_capture(fd,refresh,raw,shared,ctx,copy);
                    if !fresh{return 1;}
                    if phone_gesture_changed(cmd,reference,fresh){status=2;}
                    next=net_now()+480;
                }
                if status==2{seen=0;}
            }
            if status==1 && !box_discarded(shared,cmd){
                status=phone_exchange(fd,cmd,raw);if status<0{return 1;}
            }
        }
        if cmd==buf && !box_discarded(shared,cmd){
            store64(shared+16,status);store64(shared+8,seq);
        }
    }
    return 0;
}
fn main(argc,argv){
    h_environment(argc,argv);if argc!=4 && argc!=5{return 2;}
    let device=argc==5;if device && !h_equal(load64(argv+32),"device"){return 2;}
    let mem=h_number(load64(argv+8));let shared=box_map(mem,BOX_GUEST_BYTES);h_close(mem);
    if !shared{return 2;}
    let fd=phone_connect(load64(argv+16),load64(argv+24),device);if fd<0{return 1;}
    let result=phone_loop(fd,shared,device);tcp_close(fd);return result;
}
