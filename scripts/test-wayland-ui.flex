// Replay, renderer and seat checks on an explicitly selected compositor.
import "lib/qa-wayland.flex";

fn wu_choice(list,name,backend,driver,expected){
    let env=h_env;h_setenv("FLEX_GUI_BACKEND",backend);h_setenv("SDL_VIDEODRIVER",driver);
    let p=h_run(h_args(wl_collie,"--video-diagnostics",0,0,0,0));h_env=env;
    h_save(qa_bin(h_cat3("backend-",name,".log")),h_cat(h_out(p),h_err(p)));
    let item=qa_str(j_object(),"case",name);let wire=h_err(p);
    if expected{
        let video="wayland";if h_equal(name,"sdl-driver"){video="dummy";}
        h_check(p,0,0);h_assert(h_has(wire,h_cat("Selected backend: ",video)) && h_has(wire,h_cat("GUI backend: ",expected)),h_cat("Incorrect backend selection for ",name));
        qa_str(item,"expected",expected);
    }else{h_assert(h_status(p) && h_has(wire,"Unknown GUI backend"),"Invalid backend was accepted");}
    j_push(list,qa_flag(item,"passed",1));
}
fn wu_collie(narrow){
    wl_auto();let list=j_array();
    wu_choice(list,"auto",0,0,"wayland");wu_choice(list,"explicit-native","wayland",0,"wayland");
    wu_choice(list,"explicit-sdl","sdl2",0,"sdl2");wu_choice(list,"sdl-driver",0,"dummy","sdl2");
    wu_choice(list,"native-override","wayland","dummy","wayland");wu_choice(list,"invalid-override-rejected","invalid",0,0);
    j_save(qa_bin("backend-selection.json"),list);qa_pass("Automatic backend selection and explicit overrides");
    let fixture=wl_fixture("Hello","## Native Collie\n\nHäät and 中文, **Markdown**, `code` and a table.\n\n| Item | State |\n| --- | --- |\n| Native text | Ready |",1);
    let key="desktop-settings";if narrow{key="chat-menu";}
    qa_str(fixture,"settings_key",key);qa_flag(fixture,"narrow",narrow);j_save(qa_bin("collie-fixture.json"),fixture);
    let args=wl_replay(wl_app("collie","--frames","90"),key,300,450);qa_key(600,5,64);
    if narrow{
        // Ctrl+B opens the compact drawer. Ctrl+K focuses conversation search.
        qa_click(710,"workspace-drawer-close","workspace_drawer_close");qa_key(790,14,64);
        qa_type(940,"needle");qa_event(1100,qa_str(j_object(),"action","back"));
    }
    wl_events(args,"events");qa_pair(args,"--capture",qa_bin("collie.rgba"));wl_run("collie",args);
    let state=qa_load(qa_bin("collie-state.json"));let window=qa_load(qa_bin("collie-window.json"));wl_native(window);
    h_assert(qa_is(state,"page","chat") && qa_is(state,"draft","Häät 中文"),"Chat draft was lost during navigation");
    h_assert(cj_int(state,"sidebar_collapsed")==!narrow,"Incorrect sidebar state");
    if narrow{h_assert(qa_is(state,"query","needle"),"Compact shortcut did not focus search");}
    h_assert(j_n(window,"width")==j_n(state,"viewport_width") && j_n(window,"height")==j_n(state,"viewport_height"),"Viewport mismatch");
    wl_capture(qa_bin("collie"),j_n(window,"pixel_width"),j_n(window,"pixel_height"));
    qa_pass("Full native chat, Unicode draft, settings, sidebar shortcut and capture");
}
fn main(argc,argv){
    wl_start(argc,argv,"build/migration/wayland-ui-tests",0);
    let bench=h_real(wl_required("--benchmark"));let scenes=qa_words("scroll selection stream navigation");
    let i=0;let row=0;
    while i<h_count(scenes){
        let scene=h_at(scenes,i);let request=qa_num(qa_str(j_object(),"scene",scene),"samples",24);
        qa_flag(request,"native_feedback",qa_arg("--native-feedback")!=0);row=wl_scene(bench,scene,request);wl_native(row);
        h_assert(qa_is(row,"video_driver","wayland") && j_count(j_need(row,"cpu_work_ns"))==24 && wl_sample(row,"counters",7)==24,"Missing renderer samples");
        if qa_arg("--native-feedback"){wl_feedback(row,0);}
        if qa_arg("--require-seat"){h_assert(j_n(row,"native_seat") && j_n(row,"native_keyboard_keymap") && j_n(row,"native_keyboard_focus"),"Missing native input seat, keymap or focus");}
        qa_pass(h_cat("Native rendering and capture for ",scene));i=i+1;
    }
    if wl_collie{wu_collie(j_n(row,"width")<960);}
    return 0;
}
