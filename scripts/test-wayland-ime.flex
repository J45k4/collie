// Real Pinyin and compositor screenshots on a dedicated D-Bus/Wayland session.
import "lib/qa-wayland.flex";

global wi_client=0;
fn wi_control(tool,a,b,c){
    let p=h_spawn(h_args(tool,a,b,c,0,0),"",0);let end=net_now()+10000;
    while !h_pump(p,5){
        h_pump(wi_client,0);h_assert(net_now()<end,h_cat(tool," timed out"));
    }
    h_wait(p);h_check(p,0,0);h_pump(wi_client,0);return h_trim(h_out(p));
}
fn wi_type(label,screen){
    // Focus can replace the active Fcitx input context. Wait for two
    // consecutive acknowledgements instead of assuming a fixed start delay.
    let stable=0;let rows=j_array();let end=net_now()+8000;
    while stable<2 && net_now()<end{
        wi_control("fcitx5-remote","-o",0,0);wi_control("fcitx5-remote","-s","pinyin",0);
        h_sleep(100);
        let method=wi_control("fcitx5-remote","-n",0,0);let state=wi_control("fcitx5-remote",0,0,0);
        j_push(rows,qa_str(qa_str(j_object(),"method",method),"state",state));
        if h_equal(method,"pinyin") && h_equal(state,"2"){stable=stable+1;}else{stable=0;}
    }
    j_save(qa_bin(h_cat(label,"-activation.json")),rows);h_assert(stable==2,"Private Fcitx did not activate Pinyin");
    wi_control("wtype","-d","100","nihao");let until=net_now()+300;
    while net_now()<until{h_assert(!h_pump(wi_client,15),"Client exited before IME commit");}
    if h_has(h_executable("grim"),"/"){wi_control("grim",qa_bin(screen),0,0);}
    wi_control("wtype","-k","space",0);
}
fn wi_collie(){
    wl_fixture("Native IME check","Type a Chinese draft in the composer.",0);wl_auto();
    let args=wl_app("collie","--run-ms","6400");qa_pair(args,"--capture",qa_bin("collie.rgba"));
    wi_client=h_spawn(args,"",0);
    h_assert(qa_until(wi_client,".set_cursor_rectangle(",10000) && h_has(h_err(wi_client),"zwp_text_input_v3"),"No native composer cursor");
    wi_type("collie","collie-compositor-preedit.png");wl_finish("collie",wi_client,25000,0);
    let state=qa_load(qa_bin("collie-state.json"));let window=qa_load(qa_bin("collie-window.json"));let loop=qa_load(qa_bin("collie-loop.json"));
    h_assert(qa_is(state,"page","chat") && qa_is(state,"draft","你好"),"Chinese draft did not reach Collie");
    h_assert(qa_is(loop,"backend","wayland") && j_n(loop,"pidfd") && j_n(loop,"source_wakes") && j_n(loop,"iterations")<160,"Unexpected idle loop during IME");
    let wire=h_err(wi_client);h_assert(h_has(wire,"preedit_string(\"ni hao\"") && h_has(wire,"commit_string(\"你好\")"),"Incomplete preedit protocol");
    wl_native(window);wl_scale(window);wl_capture(qa_bin("collie"),j_n(window,"pixel_width"),j_n(window,"pixel_height"));
    qa_pass("Pinyin preedit, composer popup, committed Collie draft and event-driven service waits");
}
fn main(argc,argv){
    h_environment(argc,argv);let desktop=h_getenv("FLEX_IME_DESKTOP_RUNTIME");if !desktop{desktop=h_getenv("XDG_RUNTIME_DIR");}
    wl_start(argc,argv,"build/migration/ime-tests",1);h_timeout=40000;
    let runtime=h_real(j_s(wl_session,"XDG_RUNTIME_DIR"));let standard=h_cat("/run/user/",h_int(syscall(102,0,0,0,0,0,0)));
    h_assert(!h_equal(runtime,desktop) && !h_equal(runtime,standard) && h_len(j_s(wl_session,"DBUS_SESSION_BUS_ADDRESS")),"Refusing desktop input session");
    h_setenv("WAYLAND_DEBUG","1");let ready=qa_bin("test-ready");if h_exists(ready){h_assert(!syscall(87,ready,0,0,0,0,0),"Cannot clear readiness marker");}
    wi_client=h_spawn(h_args(h_real(wl_required("--binary")),qa_bin("test-"),0,0,0,0),"",0);
    let end=net_now()+5000;while !h_exists(ready) && net_now()<end && !h_pump(wi_client,15){}
    if !h_exists(ready){wl_log("client",wi_client);h_die("IME test client did not become ready");}
    wi_type("fixture","compositor-preedit.png");wl_finish("client",wi_client,35000,0);
    let row=qa_load(qa_bin("test-report.json"));let tx=j_need(row,"transactions");let i=0;let preedit=0;
    while i<j_count(tx){if h_len(cj_text(j_at(tx,i),"preedit")){preedit=1;}i=i+1;}
    h_assert(qa_is(row,"value","你好") && j_n(row,"saw_preedit") && j_n(row,"manager") && preedit && qa_find(tx,"commit","你好"),"Missing native input transactions");
    h_assert(!j_n(row,"sdl_loaded") && !j_n(row,"gl_error"),"Unexpected SDL or GL error");wl_scale(row);
    h_assert(j_n(row,"caret_x")>0 && j_n(row,"caret_y")>0 && j_n(row,"caret_height")>1,"Invalid candidate caret");
    wl_capture(qa_bin("test-preedit"),j_n(row,"width"),j_n(row,"height"));wl_capture(qa_bin("test-commit"),j_n(row,"width"),j_n(row,"height"));
    qa_pass("Real Fcitx Pinyin preedit, Chinese commit and caret placement");
    if wl_collie{wi_collie();}return 0;
}
