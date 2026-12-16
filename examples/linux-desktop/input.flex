// An X11 device for the disposable Podman example. Only the guest program
// decides where to click, what to type and how to interpret the returned pixels.
import "../../flexscript/libs/monolith/internal/host.flex";
global x11=0;
global xtest=0;
global gdk=0;
global display=0;
global root=0;
global pointer=0;
global rgb=0;
global scratch=0;

fn symbol(lib,name){
    let p=ffi_symbol(lib,name);h_assert(p,name);return p;
}
fn get16(p){return load8(p)+256*load8(p+1);}
fn read_all(fd,p,n,ms){
    let deadline=net_now()+ms;
    while n>0{
        let r=tcp_read(fd,p,n,deadline);if r<=0{return 0;}
        n=n-r;p=p+r;
    }
    return 1;
}
fn authenticate(fd,key){
    if !read_all(fd,scratch,32,2000){return 0;}
    let difference=0;let i=0;
    while i<32{difference=difference|(load8(scratch+i)^load8(key+i));i=i+1;}
    return !difference;
}
fn unref(p){return ffi_call(symbol(gdk,"g_object_unref"),p,0,0,0,0,0);}
fn screenshot(fd){
    // One coherent 4:1 sample of the whole 960x540 framebuffer, packed as
    // RGB332 to stay below the Collie VM's 32 KiB blob limit.
    ffi_call(symbol(x11,"XSync"),display,0,0,0,0,0);
    let frame=ffi_call(symbol(gdk,"gdk_pixbuf_get_from_window"),root,0,0,960,540,0);
    if !frame{return 0;}
    let small=ffi_call(symbol(gdk,"gdk_pixbuf_scale_simple"),frame,240,135,2,0,0);
    unref(frame);if !small{return 0;}
    let pixels=ffi_call(symbol(gdk,"gdk_pixbuf_get_pixels"),small,0,0,0,0,0);
    let channels=ffi_call_i32(symbol(gdk,"gdk_pixbuf_get_n_channels"),small,0,0,0,0,0);
    let stride=ffi_call_i32(symbol(gdk,"gdk_pixbuf_get_rowstride"),small,0,0,0,0,0);
    ffi_call(symbol(gdk,"gdk_device_get_position"),pointer,0,scratch,scratch+4,0,0);
    store8(rgb,load8(scratch));store8(rgb+1,load8(scratch+1));
    store8(rgb+2,load8(scratch+4));store8(rgb+3,load8(scratch+5));
    let y=0;
    while y<135{
        let row=pixels+y*stride;let x=0;
        while x<240{
            let p=row+x*channels;
            store8(rgb+4+y*240+x,(load8(p)&224)|((load8(p+1)>>3)&28)|(load8(p+2)>>6));
            x=x+1;
        }
        y=y+1;
    }
    unref(small);
    h_print(2,h_cat3("frame ",h_int(get16(rgb)),h_cat3(",",h_int(get16(rgb+2)),"\n")));
    return tcp_write(fd,rgb,32404,net_now()+2500);
}
fn input_loop(fd){
    let count=0;let asked=0;
    while count<2048 && read_all(fd,scratch,8,9000){
        let op=load8(scratch);let a=get16(scratch+2);let b=get16(scratch+4);
        let delay=get16(scratch+6);if delay>2500{return 0;}
        if op==1{
            if a>=960 || b>=540{return 0;}
            ffi_call(symbol(xtest,"XTestFakeMotionEvent"),display,0,a,b,0,0);
        }else if op==2{
            if a!=1 && a!=5{return 0;}
            if a==1{h_print(2,"left click\n");}else{h_print(2,"scroll down\n");}
            ffi_call(symbol(xtest,"XTestFakeButtonEvent"),display,a,1,0,0,0);
            ffi_call(symbol(xtest,"XTestFakeButtonEvent"),display,a,0,30,0,0);
        }else if op==3{
            let key=ffi_call_i32(symbol(x11,"XKeysymToKeycode"),display,a,0,0,0,0)&255;
            if !key{return 0;}
            ffi_call(symbol(xtest,"XTestFakeKeyEvent"),display,key,1,0,0,0);
            ffi_call(symbol(xtest,"XTestFakeKeyEvent"),display,key,0,8,0,0);
        }else if op==5{
            // The read-only bind mount can carry one bit back from the
            // observer. A missing, late or negative decision never clicks.
            if !asked{h_print(2,"Inspect cookie dialog\n");asked=1;}
        }else if op!=4{return 0;}
        ffi_call(symbol(x11,"XFlush"),display,0,0,0,0,0);
        if delay{h_sleep(delay);}
        if op==4 && !screenshot(fd){return 0;}
        if op==5{
            let reply=0;
            if h_exists("/demo/reject-left"){reply=1;}
            if h_exists("/demo/stop"){reply=2;}
            store8(scratch,reply);if !tcp_write(fd,scratch,1,net_now()+2000){return 0;}
        }
        count=count+1;
    }
    return 0;
}
fn main(argc,argv){
    h_environment(argc,argv);
    h_assert(h_exists("/run/.containerenv") && h_equal(h_getenv("DISPLAY"),":77"),"Run only in the demo container");
    let key=h_read("/demo/control.key");h_assert(h_file_size==32,"Missing demo key");
    x11=ffi_open("libX11.so.6");xtest=ffi_open("libXtst.so.6");gdk=ffi_open("libgdk-3.so.0");
    h_assert(x11 && xtest && gdk,"Missing desktop libraries");
    display=ffi_call(symbol(x11,"XOpenDisplay"),":77",0,0,0,0,0);
    h_assert(display && ffi_call_i32(symbol(gdk,"gdk_init_check"),0,0,0,0,0,0),"Missing virtual display");
    root=ffi_call(symbol(gdk,"gdk_get_default_root_window"),0,0,0,0,0,0);
    let screen=ffi_call(symbol(gdk,"gdk_display_get_default"),0,0,0,0,0,0);
    let seat=ffi_call(symbol(gdk,"gdk_display_get_default_seat"),screen,0,0,0,0,0);
    pointer=ffi_call(symbol(gdk,"gdk_seat_get_pointer"),seat,0,0,0,0,0);
    rgb=h_take(32404);scratch=h_take(32);
    let listener=tcp_listen("0.0.0.0","9095",2);h_assert(listener>=0,"No input socket");
    h_print(2,"Input device ready\n");
    let deadline=net_now()+180000;
    while net_now()<deadline{
        let fd=tcp_accept(listener,deadline);if fd<0{return 0;}
        let mark=h_mark();
        if authenticate(fd,key){input_loop(fd);}
        tcp_close(fd);h_reset(mark);
    }
    return 0;
}
