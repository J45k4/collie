// Real offline Podman + Firefox checks, with a scripted response stream.
import "lib/qa-desktop.flex";
import "lib/qa-pulse.flex";

fn box_test_config(root,mode){
    let cfg=qa_str(j_object(),"workspace_file",h_join(root,"agent.flexdb"));
    qa_str(cfg,"files_directory",h_join(root,"files"));qa_flag(cfg,"box_available",1);
    qa_flag(cfg,"desktop",1);qa_str(cfg,"delegation_turn","main-turn");
    j_set(cfg,"launch_apps",c_json("{\"browser\":\"Firefox\",\"container\":\"Container desktop\"}"));
    qa_flag(cfg,"box_live",mode==2);return qa_flag(cfg,"box_manual",mode==1);
}
fn box_test_prompts(){
    let root=qa_dir("ownership");h_mkdir(h_join(root,"files"));
    let markers=h_args("app_open(\"browser\")","Give to Collie","Stay signed out","saved Firefox profile",0,0);
    let mode=0;while mode<4{
        let req=c_json("{\"messages\":[{\"role\":\"user\",\"content\":\"Open the container\"}]}");
        let cfg=box_test_config(root,mode);j_set(req,"config",cfg);
        if mode==3{qa_flag(cfg,"box_live",1);qa_flag(cfg,"box_saved",1);}
        let text=j_s(qa_engine(1,root,req),"instructions");
        h_assert(h_has(text,h_at(markers,mode)) && !h_has(text,"Apps > Container desktop") && h_has(text,"desktop_view(delay_ms)")== (mode>=2),"Incorrect desktop instructions");
        if mode==3{h_assert(!h_has(text,"Stay signed out"),"Saved profile still uses guest policy");}
        req=c_json("{\"history\":[]}");if mode>=2{qa_num(cfg,"agent_id",17);}j_set(req,"config",cfg);
        qa_str(req,"source","fn main(){if desktop_click(26,519){return 9;}db_io(0,1,db_error(),db_len(db_error()));return 0;}");
        let result=qa_engine(3,root,req);
        h_assert(j_n(result,"exit_code")==0 && qa_is(result,"stdout","Start a container desktop in this chat first."),"Unexpected desktop access");
        mode=mode+1;
    }
    qa_pass("Model instructions and VM access follow desktop ownership");
}
fn box_test_sessions(){
    return qa_lines(h_out(h_ok(h_args("podman","ps","-aq","--filter","name=^collie-desktop-",0))));
}
fn box_test_clean(previous){
    let current=box_test_sessions();let i=0;
    while i<h_count(current){
        let k=0;while k<h_count(previous) && !h_equal(h_at(previous,k),h_at(current,i)){k=k+1;}
        if k==h_count(previous){return 0;}i=i+1;
    }
    return 1;
}
fn box_test_open(name,w,draft,first,second){
    qa_data=qa_dir(name);qa_select("main");let state=c_json("{\"navigation\":{\"page\":\"chat\"}}");
    qa_str(j_get(state,"navigation"),"draft",draft);qa_session("main",state);qa_width=w;
    let replies=j_array();
    if first{
        j_push(replies,qa_done(qa_tool(h_cat3("fn main(){",first,"}"),"0")));
        if second{j_push(replies,qa_done(qa_tool(h_cat3("fn main(){",second,"}"),"1")));}
        j_push(replies,qa_done(qa_message("The offline test is complete.")));
    }
    j_save(qa_fixture,replies);qa_click(200,"chat-apps","apps");
    qa_click(450,"app-open-container","launch_app");qa_click(700,"box-start","box_start");
}
fn box_test_run(ms){
    let previous=box_test_sessions();qa_replay("container",-ms);
    let end=net_now()+2500;while !box_test_clean(previous){h_assert(net_now()<end,"Leaked desktop after GUI exit");h_sleep(100);}
    h_assert(cj_int(qa_state,"box_available") && !h_len(cj_text(qa_state,"box_error")),cj_text(qa_state,"box_error"));
    return qa_load(h_join(qa_data,"sessions/main/session.json"));
}
fn box_test_broker(fd,dir,views){
    let header=h_take(16);let id=h_take(128);
    while qa_read_n(fd,header,16)==16{
        let n=load64(header);let k=load64(header+8);
        h_assert(n==12 && k>0 && k<128 && qa_read_n(fd,id,n)==n && h_bytes(id,"vmImageBytes",12),"Unexpected broker operation");
        h_assert(qa_read_n(fd,id,k)==k,"Short image request");store8(id+k,0);
        h_assert(qa_find(views,"image_id",id) && !h_has(id,"/"),"Unrecognized image ID");
        let data=h_read(h_join(dir,h_cat(id,".jpg")));let size=h_file_size;
        store64(header,size);h_assert(h_write(fd,header,8)==8 && h_write(fd,data,size)==size,"Short image response");
    }
    h_close(fd);return 0;
}
fn box_test_images(messages,views){
    // Exercise the real next-turn serialization through an independent broker.
    let root=h_join(qa_data,"sessions/main");let dir=h_join(root,"images");let pair=h_take(8);
    h_assert(!syscall(53,1,1,0,pair,0,0),"Need local socketpair");
    let host=load64(pair)&0xffffffff;let engine=load64(pair)>>32;
    let child=syscall(57,0,0,0,0,0,0);h_assert(child>=0,"Cannot start image broker");
    if !child{
        syscall(157,1,9,0,0,0,0);h_close(engine);box_test_broker(host,dir,views);
        syscall(231,0,0,0,0,0,0);
    }
    h_close(host);h_inherit_fd=engine;h_setenv("COLLIE_PLATFORM_FD",h_int(engine));
    let req=j_object();j_set(req,"config",box_test_config(root,2));
    let prior=j_array();let i=0;while i+1<j_count(messages){j_push(prior,j_at(messages,i));i=i+1;}
    j_set(req,"messages",prior);let packet=qa_engine(1,root,req);
    h_inherit_fd=-1;h_close(engine);h_setenv("COLLIE_PLATFORM_FD",0);
    h_assert(!qa_status(child),"Image broker failed");let input=j_need(packet,"input");let received=0;i=0;
    while i<j_count(input){
        let output=cj_get(j_at(input,i),"output");i=i+1;
        if output && j_kind(output)==3{
            let k=0;while k<j_count(output){
                let item=j_at(output,k);k=k+1;
                if qa_is(item,"type","input_image"){
                    let view=j_at(views,received);let raw=h_read(h_join(dir,h_cat(j_s(view,"image_id"),".jpg")));
                    let encoded=qa_b64(raw,h_file_size);let url=j_s(item,"image_url");let at=h_find(url,",");
                    h_assert(at>0 && h_equal(url+at+1,encoded),"Provider image mismatch");received=received+1;
                }
            }
        }
    }
    h_assert(received==j_count(views),"Provider dropped desktop images");
}
fn box_test_play(){
    let audio=qa_arg("--audio");let listener=0;
    if audio{qp_start();listener=qp_record();}
    let url="data:text/html,<body%20bgcolor=green%20onclick='let%20c=new%20AudioContext();let%20o=c.createOscillator();o.connect(c.destination);o.start();c.resume();this.bgColor=%22red%22'>SOUND";
    box_test_open("live",1360,"Open Firefox in the container and test the local page.",
        "if desktop_click(-1,0) || desktop_view(3000){return 5;}if !desktop_click(26,519) || !desktop_view(2400){return 2;}return 0;",
        h_cat3("if !desktop_key(\"ctrl+l\") || !desktop_type(\"",url,"\") || !desktop_key(\"enter\") || !desktop_view(550) || !desktop_move(28,88) || !desktop_click(28,88) || !desktop_view(650){return 3;}return 0;"));
    if audio{qa_click(2500,"box-sound","box_sound");}
    qa_click(3000,"composer-send","send");let duration=8500;
    if audio{qa_click(9500,"box-sound","box_sound");duration=11000;}
    let saved=box_test_run(duration);if audio{qp_check(listener);}
    h_assert(cj_int(qa_state,"box_running") && !cj_int(qa_state,"box_manual") && !cj_int(qa_state,"box_sound"),"Wrong live desktop controls");
    let messages=j_need(saved,"messages");let results=qa_result(messages);
    h_assert(j_count(results)==2,"Expected two desktop scripts");let views=j_array();let i=0;
    while i<2{
        let result=j_at(results,i);h_assert(!j_n(result,"exit_code"),j_dump(result));let items=j_need(result,"views");
        let k=0;while k<j_count(items){j_push(views,j_at(items,k));k=k+1;}i=i+1;
    }
    h_assert(j_count(views)==3,"Expected three screen views");
    let ctx=image_context();i=0;
    while i<3{
        let view=j_at(views,i);let id=j_s(view,"image_id");
        h_assert(qa_find(views,"image_id",id)==view && !h_has(id,"/"),"Duplicate or invalid image ID");
        let raw=h_read(h_join(h_join(qa_data,"sessions/main/images"),h_cat(id,".jpg")));
        h_assert(h_file_size==j_n(view,"bytes"),"Image byte count changed");
        let image=image_decode(ctx,raw,h_file_size);
        h_assert(image && image_width(image)==960 && image_height(image)==540,"Unexpected desktop JPEG");
        let pixel=image_pixels(image)+(250*960+430)*4;
        if i==1{h_assert(load8(pixel)<16 && load8(pixel+1)>112 && load8(pixel+2)<16,"Expected green test page before the click");}
        if i==2{h_assert(load8(pixel)>240 && load8(pixel+1)<16 && load8(pixel+2)<16,"Expected red test page after the click");}
        image_free(image);i=i+1;
    }
    image_context_free(ctx);box_test_images(messages,views);
    h_assert(qa_rgb(940,300)==0xff0000,"Firefox did not receive the click");
    let capture=qa_opt("--capture",0);if capture{qa_png(capture,qa_raw,qa_width,qa_height);}
    qa_pass("Firefox launched, navigated, clicked and returned three VM screenshots");
}
fn box_terra(decisions,text){
    let e=qa_done(qa_message(text));qa_str(j_need(e,"response"),"model","gpt-6.1-terra");j_push(decisions,e);return 0;
}
fn box_test_chat_stop(){
    qa_data=qa_dir("launch-stop");qa_select("main");qa_width=1360;
    let state=qa_nav("Open a browser");j_set(state,"permissions",c_json("{\"internet\":true}"));qa_session("main",state);
    let first=qa_tool("fn main(){if !app_open(\"browser\" ){return 1;}return desktop_view(2500);}","cancel");
    j_save(qa_fixture,qa_one(qa_done(first)));qa_click(230,"composer-send","send");qa_click(950,"box-stop","box_stop");
    let saved=box_test_run(4100);
    h_assert(!cj_int(qa_state,"box_running") && !cj_int(qa_state,"box_starting") && !cj_int(qa_state,"busy") &&
        qa_is(saved,"phase","done") && !h_has(j_dump(saved),"image_id") && h_has(j_dump(saved),"Cancelled."),"Stop did not cancel the opening browser");
    qa_pass("Stop during guest startup cancels the caller without returning a screen");
}
fn box_test_chat_panel(){
    qa_data=qa_dir("profiles-panel");qa_select("main");qa_width=1360;
    let state=qa_nav("Show Firefox profiles");j_set(state,"permissions",c_json("{\"internet\":false}"));qa_session("main",state);
    let first=qa_tool("fn main(){if !app_open(\"container\" ){return 1;}return 0;}","panel");
    let replies=qa_one(qa_done(first));j_push(replies,qa_done(qa_message("Choose a profile.")));j_save(qa_fixture,replies);
    qa_click(230,"composer-send","send");let saved=box_test_run(1600);
    let results=qa_result(j_need(saved,"messages"));
    h_assert(j_count(results)==1 && !cj_int(j_at(results,0),"exit_code") && !cj_int(qa_state,"box_running") &&
        !cj_int(qa_state,"box_starting") && !h_exists(h_join(qa_data,"test-browser-profiles")),"The profile chooser started a session");
    qa_shows("box-personal box-work box-open box-start window-message window-detach");qa_hides("box-stop");
    qa_pass("Chat can show the profile choices without starting Firefox or opening saved data");
}
fn box_test_delegate(interrupt,automatic){
    // Recorded decisions operate a real offline display. Only the frame the
    // specialist verifies is saved and delivered to the main conversation.
    let url="data:text/html,<body%20bgcolor=green>Collie";
    let goal=h_cat("Open Firefox and navigate to ",url);
    let name="delegated";if interrupt{name="takeover";}
    if automatic{
        qa_data=qa_dir("from-chat");qa_select("main");qa_width=1360;
    }else{box_test_open(name,1360,goal,0,0);}
    let state=c_json("{\"permissions\":{\"workers\":true,\"internet\":true},\"navigation\":{\"page\":\"chat\"}}");
    qa_str(j_need(state,"navigation"),"draft",goal);qa_session("main",state);
    let source=h_cat3("fn main(){if !delegate(\"visual\",\"desktop\",",j_dump(j_string(goal)),"){let e=db_error();db_io(0,1,e,db_len(e));return 1;}return 0;}");
    if automatic{source=h_replace(source,"if !delegate(","if !app_open(\"browser\") || !app_open(\"browser\") || !delegate(");}
    let mainReplies=qa_one(qa_done(qa_tool(source,"handoff")));j_push(mainReplies,qa_done(qa_message("Verified green screen.")));
    let decisions=j_array();
    if interrupt{box_terra(decisions,"[\"wait\",2000]");}
    if !automatic{
        box_terra(decisions,"[\"click\",26,519,2000]");
        box_terra(decisions,"[\"wait\",700]");
    }
    box_terra(decisions,"[\"key\",\"ctrl+l\",250]");box_terra(decisions,h_cat3("[\"type\",",j_dump(j_string(url)),",250]"));
    box_terra(decisions,"[\"key\",\"enter\",700]");box_terra(decisions,"[\"done\",\"green screen\"]");
    let fixture=j_object();let workers=j_object();j_set(workers,"1",decisions);j_set(fixture,"workers",workers);
    j_set(fixture,"main",mainReplies);j_save(qa_fixture,fixture);
    if automatic{
        qa_click(300,"composer-send","send");
        qa_click(4150,"window-detach","window_detach");
        qa_click(5650,"window-return","window_dock");
    }else{qa_click(2600,"composer-send","send");}
    if interrupt{
        qa_click(4000,"box-take","box_take");
        let saved=box_test_run(6200);
        h_assert(cj_int(qa_state,"box_manual") && !cj_int(qa_state,"busy"),"Takeover did not release the delegated desktop");
        let list=j_need(qa_state,"workers");
        h_assert(j_count(list)==1 && h_equal(j_value(j_at(j_at(j_at(list,0),1),2)),"cancelled"),h_cat("Worker not cancelled: ",j_dump(list)));
        h_assert(!h_has(j_dump(saved),"image_id") && !h_has(j_dump(saved),"Verified green screen."),"Cancelled delegation returned screen content");
        qa_pass("Taking over the desktop stops a pending delegated action and discards its frame");
        return 0;
    }
    let saved=box_test_run(11200);
    if automatic{
        h_assert(qa_is(qa_state,"mini_open","container") && cj_int(qa_state,"box_running") && !cj_int(qa_state,"box_profile") &&
            !cj_int(qa_state,"box_manual") && !h_exists(h_join(qa_data,"test-browser-profiles")),"The chat did not start an isolated guest browser");
        qa_shows("box-take box-stop window-detach window-message media-surface");qa_hides("apps-panel window-resize");
        h_assert(qa_is(qa_state,"window_mode","inline") && qa_is(qa_state,"window_anchor","card-0"),"Guest moved away from its message");
        qa_pass("The chat opened visible guest Firefox without an Apps click and reused it");
    }
    let messages=j_need(saved,"messages");let results=qa_result(messages);
    h_assert(j_count(results)==1 && h_has(j_dump(results),"green screen") && !cj_int(j_at(results,0),"exit_code"),h_cat("Delegation failed: ",j_dump(results)));
    let views=j_need(j_at(results,0),"views");
    h_assert(j_count(views)==1 && j_n(j_at(views,0),"width")==960 && qa_rgb(940,300)==0x008000,"Incorrect delegated screen");
    box_test_images(messages,views);
    qa_pass("Delegated worker navigated Firefox and returned its final image to the main chat");
}
// Every worker sees its own frame even after a different tab is selected.
// All three jobs are issued in one VM turn before any wait.
fn box_test_parallel(take){
    let name="parallel";if take{name="parallel-takeover";}
    qa_data=qa_dir(name);qa_select("main");qa_width=1360;
    let state=qa_nav("Open three browsers and check the colors independently.");
    j_set(state,"permissions",c_json("{\"workers\":true,\"internet\":true}"));qa_session("main",state);
    let source=h_buffer();
    h_text(source,"fn fail(n){let e=db_error();if e{db_io(0,1,e,db_len(e));}return n;}\nfn main(){");
    h_text(source,"if !browser_open(1){return fail(1);} if !browser_open(2){return fail(2);} if !browser_open(3){return fail(3);}");
    h_text(source,"if desktop_view(0) || delegate_start(\"visual\",\"desktop\",\"guess the selected screen\",\"no\",1){return fail(6);}");
    let workers=j_object();let n=1;
    while n<=3{
        let color="red";if n==2{color="green";}if n==3{color="blue";}
        let url=h_cat3("data:text/html,<body%20bgcolor=",color,h_cat(">Browser%20",h_int(n)));
        let decisions=j_array();let id=h_int(n);
        if take && n==1{
            let k=0;while k<4{box_terra(decisions,"[\"wait\",2000]");k=k+1;}
        }
        box_terra(decisions,"[\"key\",\"ctrl+l\",200]");
        box_terra(decisions,h_cat3("[\"type\",",j_dump(j_string(url)),",200]"));
        box_terra(decisions,"[\"key\",\"enter\",700]");
        box_terra(decisions,h_cat3("[\"done\",\"",color," verified\"]"));
        j_set(workers,id,decisions);
        h_text(source,h_cat3("let w",id,"=browser_start("));
        h_text(source,h_cat3(id,",",j_dump(j_string(h_cat("Open Firefox and navigate to ",url)))));
        h_text(source,h_cat3(",\"Check the color\",10); if !w",id,"{return fail(4);}"));
        n=n+1;
    }
    h_text(source,"if !delegate_wait(w3) || !delegate_wait(w2){return fail(5);}");
    if take{h_text(source,"return delegate_wait(w1)!=0;}");}
    else{h_text(source,"return !delegate_wait(w1);}");}
    let mainReplies=qa_one(qa_done(qa_tool(h_data(source),"browsers")));
    j_push(mainReplies,qa_done(qa_message("Verified blue, green and red.")));
    let fixture=j_object();j_set(fixture,"workers",workers);j_set(fixture,"main",mainReplies);j_save(qa_fixture,fixture);
    qa_click(300,"composer-send","send");
    if take{qa_click(8200,"box-take","box_take");qa_click(13300,"box-stop","box_stop");}
    else{qa_click(11200,"box-tab-2","box_switch");}
    let saved=box_test_run(17100);let messages=j_need(saved,"messages");
    if qa_capture{qa_png(h_join(qa_capture,h_cat(name,".png")),qa_raw,qa_width,qa_height);}
    let results=qa_result(messages);let result=j_at(results,0);
    h_assert(j_count(results)==1 && !cj_int(result,"exit_code"),h_cat("Could not run parallel browsers: ",j_dump(results)));
    let views=j_need(result,"views");
    h_assert(j_count(views)==3-take && h_has(j_dump(result),"red verified")==!take && h_has(j_dump(result),"blue verified") &&
        h_has(j_dump(result),"green verified"),h_cat("Missing independent reports: ",j_dump(results)));
    let ctx=image_context();let i=0;
    while i<3-take{
        let view=j_at(views,i);let id=j_s(view,"image_id");
        h_assert(qa_find(views,"image_id",id)==view && !h_has(id,"/"),"Mixed or duplicated browser screenshots");
        let raw=h_read(h_join(h_join(qa_data,"sessions/main/images"),h_cat(id,".jpg")));
        let image=image_decode(ctx,raw,h_file_size);
        h_assert(image && image_width(image)==960 && image_height(image)==540,"Bad tab frame");
        let p=image_pixels(image)+(250*960+430)*4;
        h_assert(load8(p+2-i)>112 && load8(p+(3-i)%3)<16 && load8(p+(4-i)%3)<16,"Browser frame belonged to another session");
        image_free(image);i=i+1;
    }
    image_context_free(ctx);box_test_images(messages,views);
    qa_shows("box-tab-2 box-tab-3 box-take box-stop media-surface window-detach");
    if take{qa_hides("box-tab-1");}else{qa_shows("box-tab-1");}
    h_assert(cj_int(qa_state,"box_slot")==2 && j_count(j_need(qa_state,"box_slots"))==3-take &&
        qa_rgb(qa_center_x("media-surface"),qa_center_y("media-surface"))==0x008000,"Selected tab was not painted");
    h_assert(!h_exists(h_join(qa_data,"test-browser-profiles")),"An agent opened saved browser data");
    if take{qa_pass("Takeover cancelled only Browser 1 and Stop tab left both other guests running");}
    else{qa_pass("Three Firefox sessions ran separate visual workers, routed input and returned the right pixels in reverse wait order");}
}
fn box_test_manual(){
    let text="data:text/html,<body bgcolor=green>HiCollie";
    box_test_open("manual",1360,"Pending chat draft",0,0);qa_click(2500,"box-take","box_take");
    qa_tap(3000,596,493);qa_key(5700,15,64);qa_type(5850,text);qa_key(6100,40,0);
    qa_click(6950,"box-release","box_release");let saved=box_test_run(7800);
    h_assert(cj_int(qa_state,"box_running") && !cj_int(qa_state,"box_manual") && qa_is(qa_state,"draft","Pending chat draft"),"Draft or takeover state lost");
    h_assert(!h_has(j_dump(qa_state),text) && !h_has(j_dump(saved),text),"Manual input leaked into chat");
    h_assert(qa_rgb(940,300)==0x008000,"Scaled keyboard or pointer input failed");
    qa_pass("Scaled mouse, keyboard and handoff without leaking text into chat");
}
fn box_test_interrupt(){
    box_test_open("interrupt",650,"","if !desktop_view(2500){return 1;}return desktop_click(26,519);",0);
    qa_click(2200,"box-example","box_example");qa_click(2350,"composer-send","send");
    qa_click(3100,"box-take","box_take");qa_click(3650,"box-stop","box_stop");
    qa_click(4650,"box-start","box_start");qa_click(6500,"mini-close","mini_close");
    let saved=box_test_run(7550);let tail=qa_last(j_need(saved,"messages"));
    h_assert(!cj_int(qa_state,"box_running") && !h_len(cj_text(qa_state,"mini_open")) && !cj_int(qa_state,"busy"),"Closing the panel left the desktop running");
    h_assert(qa_is(saved,"phase","done") && !cj_int(saved,"pending_execution") && qa_is(tail,"type","custom_tool_call_output") && qa_is(c_json(j_s(tail,"output")),"stderr","Cancelled."),"Missing VM cancellation result");
    let dir=h_join(qa_data,"sessions/main/images");
    if h_isdir(dir){let names=h_entries(dir);let i=0;while i<h_count(names){h_assert(!qa_suffix(h_at(names,i),".jpg"),"Cancelled VM retained an image");i=i+1;}}
    qa_pass("Takeover during execution, stop, restart and close in a narrow window");
}
fn box_profile_fixture(){
    // Keep the installed app and the regular tests on the original binaries.
    // Only the copy's launcher starts the in-container loopback test site.
    let copy=qa_dir("browser-test");
    let args=h_args("cp","-a","--",0,0,0);let i=0;
    let files=qa_words("collie collie-desktop service-native engine ui-host broker.so container-device resources");
    while i<h_count(files){h_add(args,qa_bin(h_at(files,i)));i=i+1;}
    h_add(args,copy);h_ok(args);qa_out=copy;
    let source=h_read("desktop/container/start.flex");
    source=h_replace(source,"\"process.flex\"",j_dump(j_string(h_real("desktop/container/process.flex"))));
    source=h_replace(source,"h_environment(argc,argv);","h_environment(argc,argv);test_site();");
    let script=qa_path("test-start.flex");
    h_save(script,h_cat3(source,"\n",h_read("tests/collie/firefox-site.flex")));
    h_ok(h_args(qa_cc,script,"-o",qa_bin("container-start"),0,0));
}
fn box_profiles_panel(){
    qa_click(200,"chat-apps","apps");qa_click(450,"app-open-container","launch_app");
}
fn box_profile_guards(root,personal){
    let other=qa_dir("unrelated");h_mkdir(root);
    h_assert(!syscall(88,other,personal,0,0,0,0),"Cannot create test profile link");
    box_profiles_panel();qa_click(700,"box-open","box_start");qa_replay("profile-link",-1200);
    h_assert(!cj_int(qa_state,"box_running") && h_has(cj_text(qa_state,"box_error"),"private Firefox storage") && !h_exists(h_join(other,"user.js")),"Followed a linked profile");
    h_assert(!syscall(87,personal,0,0,0,0,0),"Cannot remove test link");
    h_mkdir(personal);let lock=syscall(2,personal,0xb0000,0,0,0,0);
    h_assert(lock>=0 && !syscall(73,lock,6,0,0,0,0),"Cannot lock the temporary profile");
    box_profiles_panel();qa_click(700,"box-open","box_start");qa_replay("profile-in-use",-1300);
    h_assert(!cj_int(qa_state,"box_running") && h_has(cj_text(qa_state,"box_error"),"still using"),"Reopened a locked profile");
    box_profiles_panel();qa_click(700,"box-forget","box_forget");qa_click(900,"box-remove","box_remove");
    qa_replay("profile-in-use-clear",-1400);
    h_assert(h_isdir(personal) && h_has(cj_text(qa_state,"box_error"),"still using"),"Deleted a locked profile");
    h_close(lock);qa_pass("Linked directories and concurrent profile access are rejected");
}
fn box_profile_visit(name,id,login){
    box_profiles_panel();
    if id==2{qa_click(580,"box-work","box_select");}
    if id{qa_click(750,"box-open","box_start");}
    else{
        qa_click(750,"box-start","box_start");qa_click(2350,"box-take","box_take");
        qa_tap(2650,596,493);
    }
    // The Work worker's approved goal contains /account. Use a unique
    // fragment so a manual visit is distinguishable in the same workspace.
    let url="http://127.0.0.1:18624/account";if login{url="http://127.0.0.1:18624/signin";}
    url=h_cat3(url,"#manual-",name);
    qa_tap(4850,900,302);qa_key(5050,15,64);qa_type(5250,url);qa_key(5500,40,0);
    let saved=box_test_run(6850);
    if qa_capture{qa_png(h_join(qa_capture,h_cat(name,".png")),qa_raw,qa_width,qa_height);}
    h_assert(cj_int(qa_state,"box_running") && cj_int(qa_state,"box_manual") && cj_int(qa_state,"box_profile")==id,"Wrong Firefox ownership or profile");
    h_assert(!h_has(j_dump(qa_state),url) && !h_has(j_dump(saved),url),"Manual URL leaked into chat");
    h_assert(!h_has(j_dump(saved),"image_id"),"Manual visit added a screenshot to chat");
    return qa_rgb(940,300);
}
fn box_profile_handoff(){
    // Both turns target the same saved profile. Before release, even a
    // valid script must be denied. Afterwards only the account page is read.
    let replies=qa_one(qa_done(qa_tool("fn main(){if app_open(\"browser\") || desktop_view(0) || desktop_key(\"ctrl+l\"){return 1;}return 0;}","blocked")));
    j_push(replies,qa_done(qa_message("You have control.")));
    let manual=qa_nav("Check while I have control.");j_set(manual,"permissions",qa_flag(j_object(),"internet",1));
    j_save(qa_fixture,replies);qa_session("main",manual);
    box_profiles_panel();qa_click(700,"box-open","box_start");qa_click(3700,"composer-send","send");
    let before=qa_result(j_need(box_test_run(5100),"messages"));
    h_assert(cj_int(qa_state,"box_manual") && j_count(before)==1 && !j_n(j_at(before,0),"exit_code") && !j_count(cj_array(j_at(before,0),"views")),"Manual profile allowed a model action");
    let visit="fn main(){if !desktop_key(\"ctrl+l\") || !desktop_type(\"http://127.0.0.1:18624/account\") || !desktop_key(\"enter\") || !desktop_view(900){return 1;}return 0;}";
    replies=qa_one(qa_done(qa_tool(visit,"view")));j_push(replies,qa_done(qa_message("Checked.")));
    j_save(qa_fixture,replies);qa_session("main",qa_nav("Check the saved session."));
    box_profiles_panel();qa_click(700,"box-open","box_start");qa_click(3400,"box-stop","box_stop");
    qa_click(5350,"box-open","box_start");qa_click(8500,"box-release","box_release");
    qa_click(8800,"composer-send","send");let saved=box_test_run(11200);
    let results=qa_result(j_need(saved,"messages"));
    h_assert(j_count(results)==1 && !cj_int(qa_state,"box_manual") && cj_int(qa_state,"box_profile")==1,"Saved browser handoff failed");
    let last=j_at(results,0);
    h_assert(!j_n(last,"exit_code") && j_count(cj_array(last,"views"))==1 && qa_rgb(940,300)==0x008000,"Released browser lost its saved session");
    h_assert(!h_has(j_dump(saved),"test_login") && !h_has(j_dump(saved),"/signin"),"Login details reached the chat");
    qa_session("main",qa_nav(""));j_save(qa_fixture,j_array());
    qa_pass("Stop and reopen keep logins, and model input and screenshots need explicit handoff");
}
// On this fixture Personal is signed in and Work is signed out. Sharing
// Work must not implicitly share Personal, even in the same inline panel.
fn box_profiles_together(){
    let source="fn main(){if browser_start(1,\"Inspect private browser\",\"Not allowed\",5) || desktop_view(0){return 1;}if !browser_open(2){return 2;}let w=browser_start(2,\"Open http://127.0.0.1:18624/account\",\"Check account\",6);if !w || !delegate_wait(w){return 3;}return 0;}";
    let mainReplies=qa_one(qa_done(qa_tool(source,"pair")));j_push(mainReplies,qa_done(qa_message("Work is signed out.")));
    let decisions=j_array();box_terra(decisions,"[\"key\",\"ctrl+l\",200]");
    box_terra(decisions,"[\"type\",\"http://127.0.0.1:18624/account\",200]");
    box_terra(decisions,"[\"key\",\"enter\",700]");box_terra(decisions,"[\"done\",\"signed out\"]");
    let workers=j_object();j_set(workers,"1",decisions);
    let fixture=j_object();j_set(fixture,"workers",workers);j_set(fixture,"main",mainReplies);j_save(qa_fixture,fixture);
    let state=qa_nav("Check Work only.");j_set(state,"permissions",c_json("{\"workers\":true,\"internet\":true}"));qa_session("main",state);
    box_profiles_panel();qa_click(700,"box-open","box_start");qa_click(3900,"box-add-2","box_add");
    qa_click(7250,"box-release","box_release");qa_click(7750,"composer-send","send");
    let saved=box_test_run(13200);let slots=j_need(qa_state,"box_slots");
    if qa_capture{qa_png(h_join(qa_capture,"two-profiles.png"),qa_raw,qa_width,qa_height);}
    h_assert(j_count(slots)==2 && cj_int(j_at(slots,0),"manual") && !cj_int(j_at(slots,1),"manual") &&
        cj_int(j_at(slots,0),"profile")==1 && cj_int(j_at(slots,1),"profile")==2,"Saved profile authority not isolated");
    qa_shows("box-tab-1 box-tab-2 box-add-0 box-take");qa_hides("box-add-1 box-add-2");
    let results=qa_result(j_need(saved,"messages"));let result=j_at(results,0);
    h_assert(j_count(results)==1 && !cj_int(result,"exit_code") && j_count(cj_array(result,"views"))==1 &&
        h_has(j_dump(result),"signed out") && qa_rgb(qa_center_x("media-surface"),qa_center_y("media-surface"))==0xff0000,
        h_cat("Sharing one profile disclosed the other or failed: ",j_dump(results)));
    qa_session("main",qa_nav(""));j_save(qa_fixture,j_array());
    qa_pass("Personal and Work open together with distinct cookies and separate control grants");
}
fn box_test_profiles(){
    let original=qa_out;box_profile_fixture();
    qa_data=qa_dir("profiles");qa_select("main");qa_session("main",qa_nav(""));qa_width=1360;
    j_save(qa_fixture,j_array());box_profiles_panel();qa_replay("profiles",-1050);
    qa_shows("box-personal box-work box-open box-start");qa_hides("box-forget box-remove");
    let root=h_join(qa_data,"test-browser-profiles");let personal=h_join(root,"personal");let work=h_join(root,"work");
    h_assert(!h_exists(root),"Opening the panel created a profile");
    box_profile_guards(root,personal);
    h_assert(box_profile_visit("signed-in",1,1)==0x008000,"Firefox did not establish the test login");
    h_assert((load64(qa_stat(personal)+24)&511)==448 && !h_exists(h_join(qa_data,"browser-profiles")),"Profile is public or replay touched live data");
    h_assert(box_profile_visit("reopened",1,0)==0x008000,"Persistent cookie and site storage did not survive restart");
    qa_pass("Manual login saved automatically and survived a full restart without a chat screenshot");
    h_assert(box_profile_visit("work",2,0)==0xff0000,"Work inherited a Personal login");
    h_assert(box_profile_visit("guest",0,0)==0xff0000,"Guest inherited a saved login");
    qa_pass("Work and guest sessions start independently of Personal");
    box_profile_handoff();box_profiles_together();
    box_profiles_panel();qa_click(700,"box-forget","box_forget");qa_click(900,"box-keep","box_keep");
    qa_replay("cancel-clear",-1350);qa_shows("box-open box-forget");qa_hides("box-remove");
    h_assert(h_isdir(personal) && h_isdir(work),"A cancelled clear deleted a profile");
    box_profiles_panel();qa_click(700,"box-forget","box_forget");qa_click(950,"box-remove","box_remove");
    qa_replay("after-clear",-1600);
    h_assert(!h_exists(personal) && h_isdir(work) && cj_int(qa_state,"box_profiles")==2,"Clear did not isolate the selected profile");
    h_assert(box_profile_visit("cleared",1,0)==0xff0000,"Cleared profile remained signed in");
    qa_pass("Clearing a profile requires confirmation and only removes that profile");
    qa_out=original;
}
fn main(argc,argv){
    qa_gui(argc,argv,1360,830);
    // Keep Podman's local image storage visible while isolating the test chat.
    h_env=argv+(argc+1)*8;qa_headless();h_setenv("COLLIE_TEST_CONTAINER","1");
    h_ok(h_args("podman","image","exists",box_image_name(),0,0));
    if qa_arg("--takeover-only"){box_test_parallel(1);return 0;}
    if qa_arg("--parallel-only"){box_test_parallel(0);box_test_parallel(1);return 0;}
    if qa_arg("--auto-only"){box_test_prompts();box_test_chat_panel();box_test_chat_stop();box_test_delegate(0,1);return 0;}
    if !qa_arg("--delegate-only"){
        box_test_prompts();box_test_profiles();box_test_chat_panel();box_test_chat_stop();
        if qa_arg("--profiles-only"){return 0;}
        box_test_parallel(0);box_test_parallel(1);box_test_play();box_test_manual();box_test_interrupt();
    }
    box_test_delegate(1,0);box_test_delegate(0,0);box_test_delegate(0,1);
    return 0;
}
