// Optional desktop capability. The rest of Collie also builds on a machine
// without media headers. Only the worker process loads the multimedia stack.
fn build_streams(compiler,out){
    let pkg=h_args("pkg-config","--cflags","--libs","libportal","gstreamer-app-1.0","openssl");h_add(pkg,"gstreamer-video-1.0");
    let flags=h_run(pkg);
    if h_status(flags) || (!h_exists("/usr/include/rtc/rtc.h") && !h_exists("/usr/local/include/rtc/rtc.h")){
        h_print(2,"Skipping Streams. Install libdatachannel, libportal and GStreamer development packages.\n");
        return 0;
    }
    let temp=h_join(out,h_cat("media.new-",h_int(syscall(39,0,0,0,0,0,0))));
    let args=h_args("cc","-O2","-Wall","-Wextra","-std=c11","-fstack-protector-strong");
    h_add(args,"-shared");h_add(args,"-fPIC");h_add(args,"desktop/streams/media.c");h_add(args,"desktop/streams/portal.c");
    h_add(args,"-o");h_add(args,temp);h_add(args,"-ldatachannel");
    let words=h_out(flags);let at=0;let start=0;
    while at<=h_len(words){
        if load8(words+at)<=32{
            if at>start{h_add(args,h_slice(words+start,at-start));}start=at+1;
        }
        at=at+1;
    }
    h_check(h_run(args),0,0);
    h_assert(syscall(82,temp,h_join(out,"media.so"),0,0,0,0)==0,"Cannot replace the media adapter");
    bf_compile(compiler,"desktop/streams/main.flex",h_join(out,"collie-stream"),0);
    return 1;
}
