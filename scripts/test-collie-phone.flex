// The offline checks never touch a device. To run the live test, explicitly
// select a test emulator and share its English Google Clock app from Collie,
// or choose Share device and pass --device to test switching windows.
import "lib/qa-desktop.flex";
import "../desktop/phone/link.flex";
import "../desktop/phone/observe.flex";
import "../desktop/container/frame.flex";
// Simulate the incoming byte stream with a pipe, including a peer that
// disconnects in the middle of a response. These checks need no network.
fn phone_test_reply(op,status,length,bytes,expected){
    let pipe=h_take(8);
    h_assert(!syscall(293,pipe,0,0,0,0,0),"Cannot create the phone test pipe");
    let fd=load64(pipe)&0xffffffff;let peer=load64(pipe)>>32;
    let header=h_zero(h_take(16),16);h_copy(header,"CAP1",4);
    store8(header+7,status);store8(header+9,length>>16);store8(header+10,length>>8);store8(header+11,length);
    store8(header+12,255);store8(header+13,216);store8(header+14,255);store8(header+15,217);
    h_assert(syscall(1,peer,header,bytes,0,0,0)==bytes,"Cannot prime the phone test pipe");
    h_close(peer);
    h_assert(phone_reply(fd,op,h_take(524288),net_now()+500)==expected,"Incorrect phone response framing");
    h_close(fd);
}
fn phone_test_protocol(){
    phone_test_reply(2,1,0,12,1);phone_test_reply(2,0,0,12,0);
    phone_test_reply(2,1,4,16,-1);phone_test_reply(6,1,4,16,4);
    phone_test_reply(6,1,4,11,-1);phone_test_reply(6,1,4,15,-1);
    phone_test_reply(6,1,524289,12,-1);phone_test_reply(6,2,4,16,-1);
    let header=h_zero(h_take(64),64);let packet=h_zero(h_take(544),544);
    box_discard_through(header,4);
    h_assert(!box_discarded(header,packet),"Takeover stopped the live preview");
    store64(packet,4);h_assert(box_discarded(header,packet),"A queued input survived takeover");
    store64(packet,5);h_assert(!box_discarded(header,packet),"A new input was dropped after takeover");
    store64(packet,-4);h_assert(box_discarded(header,packet),"A queued manual input survived handoff");
    store64(packet,-5);h_assert(!box_discarded(header,packet),"A fresh manual input was discarded");
    qa_pass("Android response framing, truncation, size limits and queued input cancellation");
    h_assert(!phone_valid(0,7,1,0,0) && !phone_valid(0,8,2,3,0) && !phone_valid(0,5,2,0,1),"Single-app grant accepted device input");
    h_assert(phone_valid(1,7,1,0,0) && phone_valid(1,7,7,0,1) && phone_valid(1,5,2,0,1) &&
        phone_valid(1,8,0,539*1024+959,0),"Valid device input rejected");
    h_assert(!phone_valid(1,7,7,0,0) && !phone_valid(1,7,8,0,0) && !phone_valid(1,7,2,0,1) &&
        !phone_valid(1,8,960,1,0) && !phone_valid(1,8,540*1024,1,0) && !phone_valid(1,8,1,1,0),"Malformed device input accepted");
    qa_pass("Navigation, launch, replace and bounded swipes require an explicit device grant");
}
// Make a high-contrast frame without touching an Android device. The
// scheduler must see detail and a sustained change, not a single flash.
fn phone_test_pattern(p,shift){
    let y=0;while y<960{
        let x=0;while x<540{
            let c=40+(((x/12+y/24+shift)%2)*180);let at=p+4*(540*y+x);
            store8(at,c);store8(at+1,c);store8(at+2,c);x=x+1;
        }
        y=y+1;
    }
    return p;
}
fn phone_test_observation(){
    h_assert(phone_valid(0,6,0,1,0) && phone_valid(1,6,2000,1,0) && phone_valid(0,6,2500,0,0),"View boundary rejected");
    h_assert(!phone_valid(1,6,2001,1,0) && !phone_valid(0,6,-1,1,0) &&
        !phone_valid(1,6,1,2,0) && !phone_valid(0,6,0,1,1),"Invalid adaptive view accepted");
    let mark=h_mark();let w=phone_watch();
    h_assert(!phone_probe_in(w,0,70) && phone_probe_in(w,300,75)==300 &&
        phone_probe_in(w,1200,320)==120 && phone_probe_in(w,550,35)==550 &&
        phone_probe_in(w,1000,40)==1000 && phone_probe_in(w,2000,600)==0,"Probe scheduling or deadline");
    let left=0;while left<=2000{
        let age=0;while age<=500{
            let wait=phone_probe_in(w,left,age);
            h_assert(wait>=0 && wait<=left && (wait==left ||
                (wait+age>=440 && wait+880<left)),"Probe cannot confirm a change in time");
            store64(w,1);wait=phone_probe_in(w,left,age);store64(w,0);
            h_assert(wait>=0 && wait<=left && (wait==left ||
                (wait+age>=440 && wait+440<left)),"Probe stole the final capture slot");
            age=age+10;
        }
        left=left+1;
    }
    let black=h_zero(h_take(2073600),2073600);let one=phone_test_pattern(h_take(2073600),0);
    let two=phone_test_pattern(h_take(2073600),1);
    phone_watch_begin(w,black);
    h_assert(!phone_watch_frame(w,black,100) && !phone_watch_frame(w,one,140) &&
        !phone_watch_frame(w,one,200) && phone_watch_frame(w,one,360)==1,"Stability window");
    phone_watch_begin(w,one);
    h_assert(!phone_watch_frame(w,one,0) && !phone_watch_frame(w,one,500) &&
        !phone_watch_frame(w,black,600) && !phone_watch_frame(w,black,1100),"Unchanged or blank content");
    phone_watch_begin(w,black);
    h_assert(!phone_watch_frame(w,one,10) && !phone_watch_frame(w,two,230) &&
        phone_watch_frame(w,one,450)==2,"Sustained detailed motion");
    h_assert(!phone_watch_frame(w,black,590) && !phone_watch_frame(w,two,1100),"Stale evidence survived a placeholder");
    phone_watch_begin(w,one);
    h_assert(!phone_watch_frame(w,one,1200) && !phone_watch_frame(w,two,1800),"Evidence survived reset");
    h_assert(phone_stale(black,one,90,90) && !phone_stale(black,black,0,0),"Screen or edge guard");
    let y=0;while y<48{let x=0;while x<48{store8(black+4*(540*y+x),40);x=x+1;}y=y+1;}
    let empty=h_zero(h_take(2073600),2073600);
    h_assert(phone_stale(empty,black,2,2) && !phone_stale(empty,black,120,120),"Local change guard");
    h_assert(phone_touch_stale(empty,black,2,2,120,120) && phone_touch_stale(empty,black,120,120,2,2) &&
        !phone_touch_stale(empty,black,120,120,539,959),"Check both swipe endpoints in the shared screenshot guard");
    h_assert(phone_touch_stale(empty,empty,-1,0,1,1) && phone_touch_stale(empty,empty,1,1,540,959) &&
        phone_touch_stale(empty,empty,1,1,539,960) && !phone_touch_stale(empty,empty,0,0,0,0),"Bounded screenshot taps and swipes");
    h_reset(mark);qa_pass("Adaptive frame timing, stability, motion, placeholders and stale gesture targets");
}
fn phone_test_gates(){
    h_assert(!phone_target("","5037") && !phone_target("emulator-5554:other","5037") &&
        !phone_target("serial","65536") && !phone_target("serial","80") &&
        !phone_target("serial","-9000") && !phone_target("serial","host") &&
        phone_target("emulator-5554","5037"),"Invalid Android endpoint accepted");
    let root=qa_dir("access");h_mkdir(h_join(root,"files"));
    let mode=0;
    while mode<5{
        let cfg=qa_str(j_object(),"workspace_file",h_join(root,"agent.flexdb"));
        qa_str(cfg,"files_directory",h_join(root,"files"));qa_flag(cfg,"phone_available",1);
        qa_flag(cfg,"phone_manual",mode==1);qa_flag(cfg,"phone_live",mode==2 || mode==4);qa_flag(cfg,"box_live",mode==3);
        qa_flag(cfg,"phone_device",mode==4);
        let req=c_json("{\"messages\":[{\"role\":\"user\",\"content\":\"Check the shared Android app\"}]}");
        j_set(req,"config",cfg);let prompt=j_s(qa_engine(1,root,req),"instructions");
        h_assert(h_has(prompt,"phone_tap(x,y)")== (mode==2 || mode==4) && h_has(prompt,"desktop_click(x,y)")== (mode==3),"Controls escaped their session");
        h_assert(h_has(prompt,"phone_open_app(")==(mode==4) && h_has(prompt,"phone_swipe(")==(mode==4),"A device prompt escaped its scope");
        h_assert(h_has(prompt,"phone_view_ready(max_wait_ms)")== (mode==2 || mode==4),"Adaptive view escaped the selected session");
        if mode==2 || mode==4{
            let check=c_json("{\"history\":[]}");j_set(check,"config",cfg);
            if mode==2{
                qa_str(check,"source","fn main(){if phone_home() || phone_open_app(\"Clock\") || phone_set_text(\"test\") || phone_swipe(1,2,3,4){return 9;}db_io(0,1,db_error(),db_len(db_error()));return 0;}");
                let denied=qa_engine(3,root,check);
                h_assert(!j_n(denied,"exit_code") && qa_is(denied,"stdout","This action requires Share device on Android."),"An app session could navigate");
            }else{
                qa_str(check,"source","fn main(){if phone_swipe(540,10,99,10){return 9;}db_io(0,1,db_error(),db_len(db_error()));return 0;}");
                let bad=qa_engine(3,root,check);
                h_assert(!j_n(bad,"exit_code") && qa_is(bad,"stdout","Invalid Android swipe."),"Device swipe escaped the screen");
            }
            qa_str(check,"source","fn main(){if phone_view_ready(-1) || phone_view_ready(2001){return 9;}db_io(0,1,db_error(),db_len(db_error()));return 0;}");
            let delay=qa_engine(3,root,check);
            h_assert(!j_n(delay,"exit_code") && qa_is(delay,"stdout","An adaptive phone wait must be 0 to 2000 ms."),"Unbounded adaptive phone wait");
            qa_num(cfg,"agent_id",9);
        }
        req=c_json("{\"history\":[]}");j_set(req,"config",cfg);
        qa_str(req,"source","fn main(){if phone_view(0) || phone_view_ready(10){return 9;}db_io(0,1,db_error(),db_len(db_error()));return 0;}");
        let result=qa_engine(3,root,req);
        h_assert(!j_n(result,"exit_code") && qa_is(result,"stdout","Connect Android in this chat first."),"Unexpected phone access");
        mode=mode+1;
    }
    qa_pass("Phone controls require a selected device and live owning chat, including during takeover and Linux sessions");
}
fn phone_test_open(serial,port,draft){
    qa_pair(qa_extra,"--android-device",serial);qa_pair(qa_extra,"--android-adb-port",port);
    qa_select("main");qa_session("main",qa_nav(draft));
    qa_click(200,"chat-apps","apps");
}
fn phone_test_interrupt(serial,port){
    phone_test_open(serial,port,"Wait before switching to Stopwatch.");
    qa_click(500,"app-open-android","launch_app");qa_click(750,"box-start","box_start");
    let run=qa_tool("fn main(){if !phone_view_ready(2000){return 1;}return phone_click(\"Stopwatch\");}","wait");
    j_save(qa_fixture,qa_one(qa_done(run)));
    qa_click(2300,"composer-send","send");qa_click(2950,"box-take","box_take");
    // Click Clock in the scaled portrait preview during the cancelled wait.
    qa_tap(3500,945,666);
    // Open the city search and edit the query without adding a clock.
    qa_tap(4250,1018,555);qa_tap(5250,982,181);
    qa_type(5650,"helsinkio");qa_key(6150,42,0);
    qa_click(7050,"box-release","box_release");qa_replay("handoff",-8150);
    let saved=qa_load(h_join(qa_data,"sessions/main/session.json"));let tail=qa_last(j_need(saved,"messages"));
    h_assert(qa_is(tail,"type","custom_tool_call_output") && qa_is(c_json(j_s(tail,"output")),"stderr","Cancelled."),"Takeover did not cancel the pending phone view");
    h_assert(cj_int(qa_state,"box_running") && !cj_int(qa_state,"box_manual") && !cj_int(qa_state,"busy"),"Lost the viewer during handoff");
    h_assert(!h_has(j_dump(qa_state),"helsinki") && !h_has(j_dump(saved),"helsinki"),"Manual typing leaked into a chat");
    let dir=h_join(qa_data,"sessions/main/images");
    if h_isdir(dir){
        let files=h_entries(dir);let i=0;
        while i<h_count(files){h_assert(!qa_suffix(h_at(files,i),".jpg"),"Cancelled VM retained an Android view");i=i+1;}
    }
    qa_shows("box-take box-stop media-surface");qa_hides("box-release");
    qa_pass("Takeover cancels the phone script, keeps manual text out of chat and returns control without saving a frame");
}
fn phone_test_live(serial,port){
    h_assert(h_starts(serial,"emulator-") && phone_target(serial,port),"Use an explicitly selected test emulator.");
    h_setenv("COLLIE_TEST_ANDROID","1");
    if qa_arg("--interrupt"){return phone_test_interrupt(serial,port);}
    if qa_arg("--device"){
        phone_test_open(serial,port,"Open Clock, go Home, show recent apps and return Home.");
        qa_click(500,"app-open-android","launch_app");
        let steps=j_array();
        // A script cannot use a passive preview to authorize input.
        let open="fn main(){if phone_home(){return 9;}if !phone_view(0) || !phone_open_app(\"Clock\"){return 1;}";
        if qa_arg("--stale"){
            // This point was chosen on Home. Its patch changes when Clock
            // opens. An accepted tap or a generic Android error fails the test.
            open=h_cat(open,"if phone_tap(125,98){return 9;}let e=db_error();db_io(0,1,e,db_len(e));");
        }
        j_push(steps,qa_done(qa_tool(h_cat(open,"return 1-phone_view_ready(1400);}"),"clock")));
        // A two-second ceiling leaves room to verify early return even on
        // a rate-limited emulator. The integration test saves the VM timings.
        j_push(steps,qa_done(qa_tool("fn main(){if !phone_home() || !phone_view_ready(2000){return 2;}return 0;}","home")));
        j_push(steps,qa_done(qa_tool("fn main(){if !phone_recents() || !phone_view_ready(1200){return 3;}return 0;}","recents")));
        j_push(steps,qa_done(qa_message("Opened Clock, Home and Recents. Returning to manual control.")));
        j_save(qa_fixture,steps);
        qa_click(750,"box-start-device","box_start");qa_click(3100,"composer-send","send");
        qa_click(10300,"box-take","box_take");qa_click(10900,"phone-home","box_nav");
        qa_replay("desktop-device",-12800);
        h_assert(cj_int(qa_state,"phone_device") && cj_int(qa_state,"box_manual"),"Lost device scope on takeover");
        qa_shows("box-release phone-home phone-back phone-recents");qa_hides("box-take");
        return phone_test_frames("Android device.jpg");
    }
    phone_test_open(serial,port,"Use the shared Clock app. Start the stopwatch and pause it after a moment.");
    qa_click(500,"app-open-android","launch_app");
    let replies=j_array();
    // Start from the Clock tab and inspect it before switching to Stopwatch.
    j_push(replies,qa_done(qa_tool("fn main(){if desktop_click(26,519) || phone_tap(-1,0) || phone_view(2501){return 9;}return 1-phone_view(0);}","clock")));
    j_push(replies,qa_done(qa_tool("fn main(){if !phone_click(\"Stopwatch\") || !phone_view_ready(1200){return 2;}if !phone_tap(270,705) || !phone_view_ready(1500){return 3;}return 0;}","start")));
    j_push(replies,qa_done(qa_tool("fn main(){if !phone_tap(270,705) || !phone_view(550){return 4;}return 0;}","pause")));
    j_push(replies,qa_done(qa_message("The stopwatch test is complete.")));
    j_save(qa_fixture,replies);
    qa_click(750,"box-start","box_start");qa_click(3100,"composer-send","send");
    qa_replay("desktop-clock",-10800);
    h_assert(!cj_int(qa_state,"phone_device"),"Unexpected device grant");
    qa_shows("box-take");qa_hides("phone-navigation");
    return phone_test_frames("Android app.jpg");
}
fn phone_test_frames(label){
    let root=h_join(qa_data,"sessions/main");let saved=qa_load(h_join(root,"session.json"));
    let messages=j_need(saved,"messages");let results=qa_result(messages);
    if qa_capture{j_save(h_join(qa_capture,"results.json"),results);j_save(h_join(qa_capture,"layout.json"),qa_rows);}
    h_assert(cj_int(qa_state,"box_running") && !h_len(cj_text(qa_state,"box_error")),h_cat("Lost Android connection. ",cj_text(qa_state,"box_error")));
    qa_shows("box-stop media-surface");qa_hides("box-sound box-example");
    h_assert(j_count(results)==3,"Expected three real Flexscript VM calls");
    let i=0;let count=0;let previous="";
    while i<j_count(results){
        let result=j_at(results,i);i=i+1;h_assert(!j_n(result,"exit_code"),j_dump(result));
        if i==1 && qa_arg("--stale"){
            h_assert(h_has(cj_text(result,"stdout"),"Android target changed"),"Stale Home tap was not rejected by the desktop");
            qa_pass("A stale tap was refused after switching apps and a fresh view restored control");
        }
        let views=j_need(result,"views");let k=0;
        while k<j_count(views){
            let view=j_at(views,k);k=k+1;count=count+1;
            let id=j_s(view,"image_id");let path=h_join(h_join(root,"images"),h_cat(id,".jpg"));
            h_assert(h_len(id)==64 && !h_has(id,"/") && !h_equal(id,previous) && h_equal(h_sha(path),id) &&
                qa_is(view,"path",label) && j_n(view,"width")==540 && j_n(view,"height")==960,"Invalid or unchanged Android capture");
            previous=id;
            if qa_capture{qa_copy(path,h_join(qa_capture,h_cat3("view-",h_int(count),".jpg")));}
        }
    }
    h_assert(count==4,"Missing Android views");
    if qa_arg("--device"){qa_pass("Four real device views across Clock, Home, Recents and manual takeover");}
    else{qa_pass("A real Android window and four distinct portrait frames passed through the desktop chat VM");}
}
fn main(argc,argv){
    qa_gui(argc,argv,1280,860);phone_test_protocol();phone_test_observation();phone_test_gates();
    let serial=qa_opt("--serial",0);
    h_assert(!qa_arg("--stale") || qa_arg("--device"),"Use --stale with --device on a test emulator.");
    h_assert(!qa_arg("--device") || (serial && !qa_arg("--interrupt")),"Use --device with an explicit emulator serial and without --interrupt.");
    if serial{phone_test_live(serial,qa_opt("--port","5037"));}
    else{
        h_setenv("COLLIE_TEST_ANDROID",0);
        phone_test_open("emulator-5554","5037","");qa_replay("blocked",-1150);
        qa_hides("app-open-android");
        h_assert(!h_len(cj_text(qa_state,"phone_serial")) && !cj_int(qa_state,"box_running"),"A replay selected a real Android device");
        qa_pass("Replays cannot reach a real device by default");
    }
    return qa_report("android-share");
}
