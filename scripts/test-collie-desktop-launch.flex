// Check the native launcher's session selection without creating a window.
import "lib/qa.flex";
global la_base=0;
fn la_socket(name){
    let path=qa_path(name);let n=h_len(path);h_assert(n<108,"Socket path too long");
    let fd=syscall(41,1,0x80001,0,0,0,0);let addr=h_zero(h_take(110),110);store8(addr,1);h_copy(addr+2,path,n);
    h_assert(fd>=0 && !syscall(49,fd,addr,n+3,0,0,0),"Cannot bind private Wayland fixture");return fd;
}
fn la_compare(key,value,hidden,detected){
    let previous=h_env;let expected=j_copy(la_base);
    if key{
        h_setenv(key,value);if !h_equal(key,"COLLIE_HEADLESS"){qa_str(expected,key,value);}
    }
    if detected{qa_str(expected,"WAYLAND_DISPLAY","wayland-1");qa_str(expected,"XDG_SESSION_TYPE","wayland");}
    let args=h_args(qa_bin("collie"),"--display-environment",0,0,0,0);if hidden{h_add(args,"--hidden");}
    let actual=c_json(h_out(h_ok(args)));h_env=previous;
    h_assert(qa_same(actual,expected),h_cat("Incorrect session selection ",j_dump(actual)));
}
fn main(argc,argv){
    qa_begin(argc,argv);let original=h_env;
    h_env=h_zero(h_take(8),8);h_setenv("XDG_RUNTIME_DIR",qa_work);h_setenv("XDG_SESSION_TYPE","tty");
    la_base=qa_str(qa_str(j_object(),"XDG_RUNTIME_DIR",qa_work),"XDG_SESSION_TYPE","tty");
    la_compare(0,0,0,0);h_save(qa_path("wayland-99"),"not a socket");la_compare(0,0,0,0);
    let first=la_socket("wayland-1");la_compare(0,0,0,1);
    la_compare("DISPLAY",":99",0,0);la_compare("WAYLAND_DISPLAY","chosen-session",0,0);
    la_compare("SDL_VIDEODRIVER","dummy",0,0);la_compare("SDL_VIDEO_DRIVER","offscreen",0,0);
    la_compare("COLLIE_HEADLESS","1",0,0);la_compare(0,0,1,0);
    let second=la_socket("wayland-2");la_compare(0,0,0,0);h_close(first);h_close(second);
    qa_pass("Unique socket discovery, explicit overrides, hidden mode and ambiguity");
    h_env=original;qa_headless();h_setenv("SDL_VIDEO_DRIVER",0);
    let args=h_args(qa_bin("collie"),"--video-diagnostics",0,0,0,0);
    h_assert(h_has(h_err(h_ok(args)),"Selected backend: dummy"),"Unexpected diagnostics backend");
    h_setenv("SDL_VIDEODRIVER","collie-invalid-backend");let p=h_run(args);
    h_assert(h_status(p) && h_has(h_err(p),"SDL_VIDEODRIVER=collie-invalid-backend") && h_has(h_err(p),"GUI initialization failed: collie-invalid-backend"),"Failed backend lacks diagnostics");
    qa_pass("Success and failure diagnostics without a window");return 0;
}
