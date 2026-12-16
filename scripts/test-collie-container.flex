// Real offline Podman + Firefox checks, with a scripted response stream.
import "lib/qa-desktop.flex";
import "lib/qa-pulse.flex";

fn box_test_config(root,mode){
    let cfg=qa_str(j_object(),"workspace_file",h_join(root,"agent.flexdb"));
    qa_str(cfg,"files_directory",h_join(root,"files"));qa_flag(cfg,"box_available",1);
    qa_flag(cfg,"box_live",mode==2);return qa_flag(cfg,"box_manual",mode==1);
}
fn box_test_prompts(){
    let root=qa_dir("ownership");h_mkdir(h_join(root,"files"));
    let markers=h_args("Apps > Container desktop > Start desktop","Give to Collie","desktop_click(x,y)",0,0,0);
    let mode=0;while mode<3{
        let req=c_json("{\"messages\":[{\"role\":\"user\",\"content\":\"Open the container\"}]}");
        let cfg=box_test_config(root,mode);j_set(req,"config",cfg);
        let text=j_s(qa_engine(1,root,req),"instructions");
        h_assert(h_has(text,h_at(markers,mode)) && h_has(text,"desktop_view(delay_ms)")== (mode==2),"Incorrect desktop instructions");
        req=c_json("{\"history\":[]}");if mode==2{qa_num(cfg,"agent_id",17);}j_set(req,"config",cfg);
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
fn main(argc,argv){
    qa_gui(argc,argv,1360,830);
    // Keep Podman's local image storage visible while isolating the test chat.
    h_env=argv+(argc+1)*8;qa_headless();h_setenv("COLLIE_TEST_CONTAINER","1");
    h_ok(h_args("podman","image","exists",box_image_name(),0,0));
    box_test_prompts();box_test_play();box_test_manual();box_test_interrupt();
    return 0;
}
