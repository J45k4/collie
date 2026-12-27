// Input and display for a disposable X11 session. Commands arrive only on
// stdin. The inherited fixed-size mapping contains pixels and acknowledgments.
import "process.flex";
import "frame.flex";
global bx_x=0;
global bx_gdk=0;
global bx_test=0;
global bx_display=0;
global bx_root=0;
global bx_pointer=0;
global bx_copy=0;
global bx_shared=0;
global bx_frame=0;
global bx_seq=0;
global bx_status=0;
global bx_audio=-1;
global bx_written=0;
global bx_browser=0;
global bx_deadline=0;

// Keep managed Firefox as our child, including launches from the panel.
// Closing the display lets Firefox finish its own profile writes first.
fn bx_open_browser(){
    if !bx_browser || !boot_alive(bx_browser){
        bx_browser=boot_child(h_args("/usr/bin/firefox-esr","--no-remote","--profile","/home/demo/firefox","about:newtab",0));
    }
    return 0;
}
// XClientMessageEvent layout on the desktop's 64-bit Linux target.
fn bx_close_message(){
    let msg=h_zero(h_take(192),192);
    store64(msg,33);store64(msg+24,bx_display);
    store64(msg+40,ffi_call(bx_sym(bx_x,"XInternAtom"),bx_display,"WM_PROTOCOLS",0,0,0,0));
    store64(msg+48,32);
    store64(msg+56,ffi_call(bx_sym(bx_x,"XInternAtom"),bx_display,"WM_DELETE_WINDOW",0,0,0,0));
    return msg;
}
// X is ready before Firefox. Wait for a window on startup, and ask all
// windows to close on shutdown so Firefox can finish its storage writes.
fn bx_firefox_windows(closing){
    let screen=ffi_call(bx_sym(bx_gdk,"gdk_screen_get_default"),0,0,0,0,0,0);
    let stack=ffi_call(bx_sym(bx_gdk,"gdk_screen_get_window_stack"),screen,0,0,0,0,0);
    let msg=0;if closing{msg=bx_close_message();}
    let entry=stack;let found=0;
    while entry{
        let win=ffi_call(bx_sym(bx_gdk,"gdk_x11_window_get_xid"),load64(entry),0,0,0,0,0);
        let hint=h_zero(h_take(16),16);
        if ffi_call_i32(bx_sym(bx_x,"XGetClassHint"),bx_display,win,hint,0,0,0){
            let cls=load64(hint+8);
            if h_equal(cls,"firefox-esr") || h_equal(cls,"Firefox") || h_equal(cls,"firefox"){
                found=1;
                if closing{
                    store64(msg+32,win);
                    ffi_call(bx_sym(bx_x,"XSendEvent"),bx_display,win,0,0,msg,0);
                }
            }
            ffi_call(bx_sym(bx_x,"XFree"),load64(hint),0,0,0,0,0);
            ffi_call(bx_sym(bx_x,"XFree"),cls,0,0,0,0,0);
        }
        entry=load64(entry+8);
    }
    ffi_call(bx_sym(bx_gdk,"g_list_free_full"),stack,bx_sym(bx_gdk,"g_object_unref"),0,0,0,0);
    if closing{ffi_call(bx_sym(bx_x,"XFlush"),bx_display,0,0,0,0,0);}
    return found;
}
fn bx_close_browser(status){
    if bx_browser && boot_alive(bx_browser){
        bx_firefox_windows(1);
        let end=net_now()+2200;
        while boot_alive(bx_browser) && net_now()<end{h_sleep(20);}
    }
    return status;
}

fn bx_monitor(){
    if !h_equal(h_getenv("COLLIE_MONITOR"),"1"){return 0;}
    let args=h_args("/usr/bin/parec","--raw","--device=collie.monitor","--rate=48000","--channels=2","--format=s16le");
    h_add(args,"--latency-msec=40");let proc=h_spawn(args,"",0);
    bx_audio=load64(proc+40);store64(bx_shared+32,1);return 0;
}
fn bx_samples(){
    let budget=8;
    while bx_audio>=0 && budget{
        let at=bx_written&65535;
        let n=syscall(0,bx_audio,bx_shared+BOX_VIDEO_BYTES+at,65536-at,0,0,0);
        if n<=0{
            if n!=-11 && n!=-4{store64(bx_shared+32,0);h_close(bx_audio);bx_audio=-1;}
            return 0;
        }
        bx_written=bx_written+n;store64(bx_shared+24,bx_written& -4);budget=budget-1;
    }
    return 0;
}

fn bx_sym(lib,name){let p=ffi_symbol(lib,name);h_assert(p,name);return p;}
fn bx_unref(p){return ffi_call(bx_sym(bx_gdk,"g_object_unref"),p,0,0,0,0,0);}
fn bx_capture(){
    ffi_call(bx_sym(bx_x,"XSync"),bx_display,0,0,0,0,0);
    let frame=ffi_call(bx_sym(bx_gdk,"gdk_pixbuf_get_from_window"),bx_root,0,0,960,540,0);
    if !frame{return 0;}
    let rgba=ffi_call(bx_sym(bx_gdk,"gdk_pixbuf_add_alpha"),frame,0,0,0,0,0);
    bx_unref(frame);if !rgba{return 0;}
    let pixels=ffi_call(bx_sym(bx_gdk,"gdk_pixbuf_get_pixels"),rgba,0,0,0,0,0);
    let stride=ffi_call_i32(bx_sym(bx_gdk,"gdk_pixbuf_get_rowstride"),rgba,0,0,0,0,0);
    if !pixels || stride!=3840{bx_unref(rgba);return 0;}
    let target=box_pixels(bx_shared,bx_frame+1);
    ffi_call(bx_copy,target,pixels,2073600,0,0,0);bx_unref(rgba);
    // GDK's framebuffer excludes the pointer. Draw it at the X server's
    // reported position so the displayed and observed frames agree.
    let pos=h_zero(h_take(16),16);
    ffi_call(bx_sym(bx_gdk,"gdk_device_get_position"),bx_pointer,0,pos,pos+8,0,0);
    let x=load64(pos);let y=load64(pos+8);let r=0;
    while r<16 && y+r<540{
        let col=0;while col<=r*2/3 && x+col<960{
            let p=target+((y+r)*960+x+col)*4;let c=255;
            if !col || col==r*2/3 || r==15{c=16;}
            store8(p,c);store8(p+1,c);store8(p+2,c);col=col+1;
        }
        r=r+1;
    }
    bx_frame=bx_frame+1;store64(bx_shared,bx_frame);
    store64(bx_shared+16,bx_status);store64(bx_shared+8,bx_seq);return 1;
}
fn bx_key(sym,down){
    let code=ffi_call_i32(bx_sym(bx_x,"XKeysymToKeycode"),bx_display,sym,0,0,0,0)&255;
    if !code{return 0;}
    return ffi_call_i32(bx_sym(bx_test,"XTestFakeKeyEvent"),bx_display,code,down,0,0,0);
}
fn bx_press(sym,ctrl,shift,alt){
    if !sym{return 0;}
    if ctrl{bx_key(65507,1);}if shift{bx_key(65505,1);}if alt{bx_key(65513,1);}
    let ok=bx_key(sym,1) && bx_key(sym,0);
    if alt{bx_key(65513,0);}if shift{bx_key(65505,0);}if ctrl{bx_key(65507,0);}
    return ok;
}
fn bx_shortcut(text){
    let ctrl=0;let shift=0;let alt=0;
    while h_len(text)>1 && h_find(text,"+")>=0{
        if h_starts(text,"ctrl+"){ctrl=1;text=text+5;}
        else if h_starts(text,"alt+"){alt=1;text=text+4;}
        else if h_starts(text,"shift+"){shift=1;text=text+6;}
        else{return 0;}
    }
    if h_equal(text,"enter"){text="Return";}else if h_equal(text,"backspace"){text="BackSpace";}
    else if h_equal(text,"esc"){text="Escape";}else if h_equal(text,"pageup"){text="Page_Up";}
    else if h_equal(text,"pagedown"){text="Page_Down";}
    if h_len(text)>1 && !h_equal(text,"space") && !h_equal(text,"minus") && !h_equal(text,"plus"){
        if load8(text)>=97 && load8(text)<=122{store8(text,load8(text)-32);}
    }
    let sym=ffi_call(bx_sym(bx_x,"XStringToKeysym"),text,0,0,0,0,0);
    if h_len(text)==1{sym=load8(text);}
    return bx_press(sym,ctrl,shift,alt);
}
fn bx_type(text){
    let i=0;
    while load8(text+i){
        let c=load8(text+i);if c<32 || c>126{return 0;}
        // Use the unshifted US key. Looking up '<' directly can select
        // the additional ISO key, which yields '>' when Shift is held.
        let at=h_find("~!@#$%^&*()_+{}|:\"<>?",h_slice(text+i,1));
        let shifted=at>=0;
        if shifted{c=load8("`1234567890-=[]\\;',./"+at);}
        else if c>=65 && c<=90{shifted=1;c=c+32;}
        if !bx_press(c,0,shifted,0){return 0;}i=i+1;
    }
    return 1;
}
fn bx_button(code){
    ffi_call(bx_sym(bx_test,"XTestFakeButtonEvent"),bx_display,code,1,0,0,0);
    ffi_call(bx_sym(bx_test,"XTestFakeButtonEvent"),bx_display,code,0,12,0,0);return 1;
}
fn bx_command(buf){
    let op=load64(buf+8);let a=load64(buf+16);let b=load64(buf+24);
    let text=buf+32;store8(buf+544,0);
    if op==1 || op==2{
        if a<0 || a>=960 || b<0 || b>=540{return 0;}
        ffi_call(bx_sym(bx_test,"XTestFakeMotionEvent"),bx_display,0,a,b,0,0);
        if op==2{if h_equal(text,"right"){bx_button(3);}else{bx_button(1);}}return 1;
    }
    if op==3{
        if !a || a< -12 || a>12{return 0;}let button=5;if a<0{button=4;a=0-a;}
        while a{bx_button(button);a=a-1;}return 1;
    }
    if op==4{return bx_shortcut(text);}
    if op==5{return bx_type(text);}
    if op==6 && a>=0 && a<=2500{return 1;}
    return 0;
}
fn main(argc,argv){
    h_environment(argc,argv);
    h_assert(argc==2 && h_exists("/run/.containerenv") && h_equal(h_getenv("DISPLAY"),":77"),"Private container display required");
    let fd=h_number(load64(argv+8));
    bx_shared=box_map(fd,BOX_GUEST_BYTES);h_assert(bx_shared>0,"No display buffer");h_close(fd);
    bx_x=ffi_open("libX11.so.6");bx_test=ffi_open("libXtst.so.6");bx_gdk=ffi_open("libgdk-3.so.0");
    bx_copy=bx_sym(ffi_open("libc.so.6"),"memcpy");
    bx_display=ffi_call(bx_sym(bx_x,"XOpenDisplay"),":77",0,0,0,0,0);
    h_assert(bx_display && ffi_call_i32(bx_sym(bx_gdk,"gdk_init_check"),0,0,0,0,0,0),"No container X server");
    bx_root=ffi_call(bx_sym(bx_gdk,"gdk_get_default_root_window"),0,0,0,0,0,0);
    let display=ffi_call(bx_sym(bx_gdk,"gdk_display_get_default"),0,0,0,0,0,0);
    let seat=ffi_call(bx_sym(bx_gdk,"gdk_display_get_default_seat"),display,0,0,0,0,0);
    bx_pointer=ffi_call(bx_sym(bx_gdk,"gdk_seat_get_pointer"),seat,0,0,0,0,0);
    bx_monitor();
    let opening=h_equal(h_getenv("COLLIE_OPEN_FIREFOX"),"1");let mapped=0;
    if h_equal(h_getenv("COLLIE_SAVED_FIREFOX"),"1") || opening{
        bx_deadline=net_now()+3590000;bx_open_browser();
    }
    let buf=h_take(545);let poll=h_take(16);let used=0;let pending=0;let due=0;let next=0;
    let mark=h_mark();
    while 1{
        h_reset(mark);bx_samples();let now=net_now();
        if pending && now>=due{bx_seq=pending;pending=0;next=0;}
        if now>=next{
            if bx_deadline{
                if now>=bx_deadline{return bx_close_browser(0);}
                if !syscall(87,"/home/demo/runtime/open-firefox",0,0,0,0,0){bx_open_browser();}
            }
            if opening{
                if !bx_firefox_windows(0){mapped=0;}
                else if !mapped{mapped=now;}
                else if now-mapped>=200{store64(bx_shared+48,bx_frame+1);opening=0;}
            }
            if !bx_capture(){return bx_close_browser(1);}next=now+50;
        }
        let timeout=next-net_now();if pending && due<next{timeout=due-net_now();}if timeout<0{timeout=0;}
        store64(poll,1<<32);store64(poll+8,(1<<32)|(bx_audio&0xffffffff));
        let ready=syscall(7,poll,2,timeout,0,0,0);
        if ready<0 && ready!=-4{return bx_close_browser(1);}
        if ready>0 && load64(poll)>>48{
            let n=syscall(0,0,buf+used,544-used,0,0,0);if n<=0{return bx_close_browser(0);}used=used+n;
            if used==544{
                used=0;
                if !box_discarded(bx_shared,buf){
                    bx_status=bx_command(buf);ffi_call(bx_sym(bx_x,"XFlush"),bx_display,0,0,0,0,0);
                    pending=load64(buf);due=net_now();
                    if bx_status && load64(buf+8)==6{due=due+load64(buf+16);}
                }
            }
        }
    }
    return 0;
}
