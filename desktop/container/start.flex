// Init for a single disposable Podman session. The inherited display mapping
// and stdin are passed to the input device only. Demo mode has no mapping.
import "process.flex";

fn boot_config(saved){
    let home="/home/demo";h_mkdir("/home/demo/firefox");
    let prefs=h_buffer();
    if saved{
        // Keep this lock in the display process across exec, never in the
        // children. A second container must not write the same profile.
        let lock=syscall(2,"/home/demo/firefox",0x30000,0,0,0,0);
        h_assert(lock>=0 && !syscall(73,lock,6,0,0,0,0),"Firefox profile is already open");
        // Keep site sessions. Do not invite users to save passwords or
        // reopen sensitive tabs after an interrupted session.
        h_text(prefs,"user_pref(\"signon.rememberSignons\", false);\n");
        h_text(prefs,"user_pref(\"signon.autofillForms\", false);\n");
        h_text(prefs,"user_pref(\"browser.formfill.enable\", false);\n");
        h_text(prefs,"user_pref(\"browser.sessionstore.resume_from_crash\", false);\n");
        h_text(prefs,"user_pref(\"browser.sessionstore.resume_session_once\", false);\n");
    }
    h_text(prefs,"user_pref(\"browser.aboutwelcome.enabled\", false);\n");
    h_text(prefs,"user_pref(\"layout.css.devPixelsPerPx\", \"0.85\");\n");
    h_text(prefs,"user_pref(\"browser.startup.homepage_override.mstone\", \"ignore\");\n");
    h_text(prefs,"user_pref(\"browser.startup.firstrunSkipsHomepage\", true);\n");
    h_text(prefs,"user_pref(\"browser.shell.checkDefaultBrowser\", false);\n");
    h_text(prefs,"user_pref(\"browser.newtabpage.activity-stream.feeds.topsites\", false);\n");
    h_text(prefs,"user_pref(\"browser.newtabpage.activity-stream.feeds.section.topstories\", false);\n");
    h_text(prefs,"user_pref(\"browser.newtabpage.activity-stream.showSponsored\", false);\n");
    h_text(prefs,"user_pref(\"browser.urlbar.suggest.searches\", false);\n");
    h_text(prefs,"user_pref(\"browser.urlbar.suggest.quicksuggest.sponsored\", false);\n");
    h_text(prefs,"user_pref(\"browser.urlbar.suggest.quicksuggest.nonsponsored\", false);\n");
    h_text(prefs,"user_pref(\"browser.startup.page\", 0);\n");
    h_text(prefs,"user_pref(\"browser.warnOnQuit\", false);\n");
    h_text(prefs,"user_pref(\"browser.tabs.warnOnClose\", false);\n");
    h_text(prefs,"user_pref(\"datareporting.healthreport.uploadEnabled\", false);\n");
    h_text(prefs,"user_pref(\"datareporting.policy.dataSubmissionEnabled\", false);\n");
    h_text(prefs,"user_pref(\"toolkit.telemetry.enabled\", false);\n");
    h_text(prefs,"user_pref(\"media.autoplay.default\", 5);\n");
    // Replace the directory entry instead of following a link in a reused profile.
    let file="/home/demo/firefox/user.js";
    if saved{
        syscall(87,file,0,0,0,0,0);
        let out=syscall(2,file,0xa00c1,384,0,0,0);
        h_assert(out>=0 && h_write(out,h_data(prefs),h_size(prefs))==h_size(prefs),"Cannot configure saved Firefox");
        h_close(out);
    }else{h_save(file,h_data(prefs));}
    let browser=h_buffer();
    h_text(browser,"[Desktop Entry]\n");
    h_text(browser,"Type=Application\n");
    h_text(browser,"Name=Firefox\n");
    if saved || h_equal(h_getenv("COLLIE_OPEN_FIREFOX"),"1"){h_text(browser,"Exec=/usr/bin/touch /home/demo/runtime/open-firefox\n");}
    else{h_text(browser,"Exec=/usr/bin/firefox-esr --no-remote --profile /home/demo/firefox about:newtab\n");}
    h_text(browser,"Icon=/usr/share/icons/hicolor/48x48/apps/firefox-esr.png\n");
    h_text(browser,"Terminal=false\n");
    h_save(h_join(home,"firefox.desktop"),h_data(browser));
    let wm=h_buffer();
    h_text(wm,"<JWM>\n<Desktops width=\"1\" height=\"1\"/>\n");
    h_text(wm,"<Group><Class>firefox-esr</Class><Class>Firefox</Class><Class>firefox</Class><Name>Navigator</Name><Option>notitle</Option><Option>noborder</Option>\n");
    h_text(wm,"<Option>hmax</Option><Option>vmax</Option></Group>\n");
    h_text(wm,"<Key mask=\"A\" key=\"Tab\">next</Key><Key mask=\"A\" key=\"F4\">close</Key>\n</JWM>\n");
    h_save(h_join(home,".jwmrc"),h_data(wm));
    let panel=h_buffer();
    h_text(panel,"rounded = 0\n");
    h_text(panel,"border_width = 0\n");
    h_text(panel,"background_color = #142035 100\n");
    h_text(panel,"rounded = 5\n");
    h_text(panel,"border_width = 0\n");
    h_text(panel,"background_color = #284365 100\n");
    h_text(panel,"panel_items = LTC\n");
    h_text(panel,"panel_size = 100% 44\n");
    h_text(panel,"panel_position = bottom center horizontal\n");
    h_text(panel,"panel_background_id = 1\n");
    h_text(panel,"panel_padding = 8 4 8\n");
    h_text(panel,"panel_monitor = all\n");
    h_text(panel,"launcher_padding = 2 0 6\n");
    h_text(panel,"launcher_background_id = 1\n");
    h_text(panel,"launcher_icon_size = 34\n");
    h_text(panel,"launcher_item_app = /home/demo/firefox.desktop\n");
    h_text(panel,"taskbar_mode = single_desktop\n");
    h_text(panel,"taskbar_background_id = 1\n");
    h_text(panel,"task_icon = 1\n");
    h_text(panel,"task_text = 1\n");
    h_text(panel,"task_padding = 8 2 6\n");
    h_text(panel,"task_font = DejaVu Sans 9\n");
    h_text(panel,"task_font_color = #ecf2f7 100\n");
    h_text(panel,"task_maximum_size = 280 34\n");
    h_text(panel,"task_active_background_id = 2\n");
    h_text(panel,"time1_format = %H:%M\n");
    h_text(panel,"time1_font = DejaVu Sans Bold 10\n");
    h_text(panel,"time2_format = Debian Linux\n");
    h_text(panel,"time2_font = DejaVu Sans 8\n");
    h_text(panel,"clock_font_color = #e6edf7 100\n");
    h_text(panel,"clock_padding = 6 0\n");
    h_text(panel,"tooltip = 0\n");
    h_save(h_join(home,"tint2rc"),h_data(panel));
}

fn boot_symbol(lib,name){let p=ffi_symbol(lib,name);h_assert(p,h_cat("Missing runtime symbol ",name));return p;}
fn boot_broadcast(x,wm,panel){
    // Only the explicit recording demo uses RTSP. Never bind a server in
    // interactive mode, where frames stay in the inherited memory mapping.
    let key=h_trim(h_read("/demo/stream.key"));h_assert(h_len(key)>=16 && h_len(key)<=128,"Invalid demo path");
    let i=0;while load8(key+i){let c=load8(key+i);h_assert((c>=48 && c<=57)||(c>=97 && c<=102),"Invalid demo path");i=i+1;}
    let gst=ffi_open("libgstreamer-1.0.so.0");let rtsp=ffi_open("libgstrtspserver-1.0.so.0");let glib=ffi_open("libglib-2.0.so.0");
    h_assert(gst && rtsp && glib,"Install GStreamer and its RTSP server in the demo image");
    ffi_call(boot_symbol(gst,"gst_init"),0,0,0,0,0,0);
    let server=ffi_call(boot_symbol(rtsp,"gst_rtsp_server_new"),0,0,0,0,0,0);
    let factory=ffi_call(boot_symbol(rtsp,"gst_rtsp_media_factory_new"),0,0,0,0,0,0);
    h_assert(server && factory,"Cannot create demo stream");
    ffi_call(boot_symbol(rtsp,"gst_rtsp_media_factory_set_shared"),factory,1,0,0,0,0);
    let pipeline=h_cat3("( ximagesrc display-name=:77 show-pointer=true use-damage=false do-timestamp=true ! video/x-raw,framerate=20/1 ! videoconvert ! video/x-raw,format=I420 ",
        "! x264enc tune=zerolatency speed-preset=ultrafast bitrate=2600 key-int-max=16 threads=1 sliced-threads=false ",
        "! video/x-h264,profile=constrained-baseline ! rtph264pay name=pay0 pt=96 config-interval=-1 )");
    ffi_call(boot_symbol(rtsp,"gst_rtsp_media_factory_set_launch"),factory,pipeline,0,0,0,0);
    let mounts=ffi_call(boot_symbol(rtsp,"gst_rtsp_server_get_mount_points"),server,0,0,0,0,0);
    ffi_call(boot_symbol(rtsp,"gst_rtsp_mount_points_add_factory"),mounts,h_cat("/",key),factory,0,0,0);
    h_assert(ffi_call_i32(boot_symbol(rtsp,"gst_rtsp_server_attach"),server,0,0,0,0,0),"Cannot start demo stream");
    let device=boot_child(h_args("/demo/input",0,0,0,0,0));
    let dispatch=boot_symbol(glib,"g_main_context_iteration");h_print(1,"Private desktop ready\n");
    while boot_alive(x) && boot_alive(wm) && boot_alive(panel) && boot_alive(device){
        let n=0;while n<64 && ffi_call_i32(dispatch,0,0,0,0,0,0){n=n+1;}
        h_sleep(5);
    }
    return 1;
}
fn main(argc,argv){
    h_environment(argc,argv);
    h_assert(h_exists("/run/.containerenv") && h_equal(h_getenv("DISPLAY"),":77") && h_equal(h_getenv("HOME"),"/home/demo"),"Run in the disposable Collie desktop container");
    h_setenv("GDK_BACKEND","x11");h_setenv("MOZ_ENABLE_WAYLAND","0");
    h_setenv("XDG_RUNTIME_DIR","/home/demo/runtime");h_mkdir("/home/demo/runtime");
    let args=h_args("Xvfb",":77","-screen","0","960x540x24","-nolisten");
    h_add(args,"tcp");h_add(args,"-noreset");let x=boot_child(args);
    let i=0;let ready=0;while !ready && i<100 && boot_alive(x){
        ready=!h_status(h_run(h_args("xdpyinfo",0,0,0,0,0)));
        if !ready{h_sleep(40);}i=i+1;
    }
    h_assert(ready && boot_alive(x),"Private X display did not start");
    boot_config(h_getenv("COLLIE_FRAME_FD") && h_equal(h_getenv("COLLIE_SAVED_FIREFOX"),"1"));
    let wm=boot_child(h_args("jwm",0,0,0,0,0));
    h_sleep(400);h_ok(h_args("xsetroot","-solid","#224267","-cursor_name","left_ptr",0));
    let panel=boot_child(h_args("tint2","-c","/home/demo/tint2rc",0,0,0));
    let fd=h_getenv("COLLIE_FRAME_FD");
    if !fd{return boot_broadcast(x,wm,panel);}
    // The only capture source is our own private virtual output.
    h_setenv("COLLIE_MONITOR",0);
    if h_exists("/usr/bin/pulseaudio"){
        let pulse=h_args("pulseaudio","--start","--exit-idle-time=-1","-n","--load=module-native-protocol-unix",
            "--load=module-null-sink sink_name=collie rate=48000 channels=2");
        if !h_status(h_run(pulse)){h_setenv("COLLIE_MONITOR","1");}
    }
    let device=h_args("/demo/device",fd,0,0,0,0);
    syscall(59,"/demo/device",device+8,h_env,0,0,0);h_die("Cannot launch the desktop device");
}
