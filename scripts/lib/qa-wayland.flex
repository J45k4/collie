// Real compositor tests. Never fall back to another display or a live chat.
import "qa-system.flex";
import "qa-desktop.flex";

global wl_collie=0;
global wl_session=0;
fn wl_required(key){
    let value=qa_opt(key,0);h_assert(value && h_len(value),h_cat("Expected ",key));return value;
}
fn wl_start(argc,argv,fallback,private){
    qa_begin(argc,argv);h_timeout=30000;
    if !qa_arg("--out"){h_assert(fallback,"Expected --out");qa_out=h_absolute(fallback);}
    h_mkdir(qa_out);
    let path=qa_opt("--session",0);
    if !path{
        h_assert(!private,"Expected --session");
        let s=qa_str(j_object(),"XDG_RUNTIME_DIR",h_real(wl_required("--runtime")));
        qa_str(s,"WAYLAND_DISPLAY",wl_required("--display"));path=qa_path("session.json");j_save(path,s);
    }
    wl_session=qy_session(path,private);
    h_setenv("DISPLAY",0);h_setenv("HYPRLAND_INSTANCE_SIGNATURE",0);h_setenv("COLLIE_HEADLESS","1");
    if qa_arg("--collie"){wl_collie=h_real(wl_required("--collie"));}
}
fn wl_auto(){
    h_setenv("FLEX_GUI_BACKEND",0);h_setenv("SDL_VIDEODRIVER",0);h_setenv("SDL_VIDEO_DRIVER",0);
}
fn wl_log(name,p){
    h_save(qa_bin(h_cat(name,".stdout.log")),h_out(p));h_save(qa_bin(h_cat(name,".stderr.log")),h_err(p));
}
fn wl_finish(name,p,ms,code){qa_wait(p,ms);wl_log(name,p);return h_check(p,code,0);}
fn wl_run(name,args){return wl_finish(name,h_spawn(args,"",0),30000,0);}
fn wl_capture(base,w,h){qa_png(h_cat(base,".png"),qa_pixels(h_cat(base,".rgba"),w,h),w,h);}
fn wl_native(window){
    h_assert(qa_is(window,"backend","wayland") && !j_n(window,"sdl_loaded"),"Expected native Wayland without SDL");
}
fn wl_scale(window){
    if qa_arg("--expect-scale"){h_assert(j_n(window,"scale")==h_number(wl_required("--expect-scale")),"Wrong output scale");}
}
fn wl_fixture(question,answer,workspace){
    qa_data=qa_bin(h_cat("data-",qa_random(6)));qa_events=j_array();qa_fixture=qa_bin("fixture.json");h_save(qa_fixture,"[]");
    let messages=j_array();let cards=j_array();let saved=j_object();
    j_push(messages,qa_str(qa_str(j_object(),"role","user"),"content",question));
    j_push(messages,qa_str(qa_str(j_object(),"role","assistant"),"content",answer));
    j_push(cards,qa_str(qa_str(j_object(),"kind","user"),"text",question));
    j_push(cards,qa_str(qa_str(j_object(),"kind","assistant"),"text",answer));
    j_set(saved,"messages",messages);j_set(saved,"archive",messages);j_set(saved,"cards",cards);
    if workspace{j_set(saved,"navigation",qa_str(qa_num(j_object(),"workspace_mode",1),"page","chat"));}
    qa_session("conversation-0",saved);qa_select("conversation-0");
    let fixture=qa_str(j_object(),"data",qa_data);j_save(qa_bin("collie-fixture.json"),fixture);return fixture;
}
fn wl_app(name,option,value){
    let args=h_args(wl_collie,option,value,"--fixture",qa_fixture,0);qa_pair(args,"--data",qa_data);
    qa_pair(args,"--dump-state",qa_bin(h_cat(name,"-state.json")));qa_pair(args,"--dump-window",qa_bin(h_cat(name,"-window.json")));
    qa_pair(args,"--dump-loop",qa_bin(h_cat(name,"-loop.json")));return args;
}
fn wl_replay(args,key,account,back){
    // Sidebar and compact search shortcuts belong to the multi-chat workspace.
    h_add(args,"--multi-chat");qa_type(100,"Häät 中文");qa_click(220,key,"menu");
    qa_click_id(account,"settings-nav-account","settings_section",2);qa_event(back,qa_str(j_object(),"action","back"));
    return args;
}
fn wl_events(args,name){
    let path=qa_bin(h_cat(name,".json"));j_save(path,qa_events);return qa_pair(args,"--events",path);
}
fn wl_scene(bench,name,request){
    let base=qa_bin(name);let path=h_cat(base,".request.json");
    qa_str(request,"output",h_cat(base,".result.json"));qa_str(request,"capture",h_cat(base,".rgba"));j_save(path,request);
    wl_run(name,h_args(bench,path,0,0,0,0));let row=qa_load(j_s(request,"output"));
    let w=j_n(row,"pixel_width");let h=j_n(row,"pixel_height");
    h_assert(w>0 && h>0 && qa_size(j_s(request,"capture"))==w*h*4,"Benchmark capture dimensions differ");
    return row;
}
fn wl_sample(row,key,i){return j_value(j_at(j_need(row,key),i));}
fn wl_lengths(row,keys,size){
    let list=qa_words(keys);let i=0;
    while i<h_count(list){let key=h_at(list,i);h_assert(j_count(j_need(row,key))==size,h_cat("Wrong length for ",key));i=i+1;}
}
fn wl_feedback(row,strict){
    let records=j_need(row,"presentation_records");let presented=j_n(row,"presented_updates");
    h_assert(j_n(row,"presentation_feedback") && j_count(records)==24 && presented>0 && presented+j_n(row,"discarded_updates")==24,"Missing compositor feedback");
    if strict{h_assert(presented==24,"Compositor discarded a measured update");}
    let i=0;while i<24{
        let r=j_at(records,i);let status=j_n(r,"status");h_assert(j_n(r,"tag")==i+1,"Wrong feedback order");
        if status==1{
            let time=j_n(r,"presented_ns");
            h_assert(time>=j_n(r,"submit_ns") && j_n(r,"submit_ns")>=j_n(r,"origin_ns"),"Invalid presentation timestamp");
            if strict{h_assert(j_n(r,"received_ns")>=time,"Presentation receipt is earlier than the frame");}
        }else{h_assert(!strict && status==2,"Unexpected presentation status");}
        i=i+1;
    }
}
