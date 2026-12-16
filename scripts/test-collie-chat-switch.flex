// Stress cached tab switches and input ordering using generated private data.
import "lib/qa-workspace.flex";
import "lib/qa-system.flex";
global cs_ids=0;
global cs_out=0;
fn cs_file(name){return h_join(cs_out,name);}
fn cs_seed(){
    cs_ids=c_json("[1,3,4,5,6,7]");let panels=j_array();let i=0;
    while i<6{
        let n=h_int(i);let sid=h_cat("switch-",n);let title=h_cat("Chat ",n);
        let text=h_cat3(h_cat("## ",title),"\n\nHäät 中文 👋 with **formatting** and [a link](example.txt).\n\n",qa_repeat("A bounded transcript paragraph.\n\n",24));
        let question=h_cat("Question ",n);let rows=j_push(qa_one(qa_history("user",question)),qa_history("assistant",text));
        let saved=qa_nav(h_cat("draft-",n));qa_num(j_need(saved,"navigation"),"workspace_mode",1);j_set(saved,"messages",rows);j_set(saved,"archive",rows);
        j_set(saved,"cards",j_push(qa_one(qa_card("user",question)),qa_card("assistant",text)));qa_session(sid,saved);
        let panel=qa_str(qa_str(qa_str(j_object(),"kind","chat"),"title",title),"session_id",sid);j_push(panels,j_set(panel,"id",j_at(cs_ids,i)));i=i+1;
    }
    j_save(h_join(qa_data,"settings.json"),c_json("{\"current\":\"switch-0\",\"model\":\"gpt-6.1-sol\"}"));
    let ws=c_json("{\"version\":1,\"next\":7,\"focused\":1,\"root\":{\"id\":2,\"active\":1},\"side\":\"chats\"}");
    j_set(j_need(ws,"root"),"tabs",cs_ids);j_save(qw_layout(),j_set(ws,"panels",panels));
    i=0;while i<120{qw_tab(250,j_value(j_at(cs_ids,i%6)));i=i+1;}
    qa_key(251,4,64);qa_type(252,"typed into latest chat");
}
fn cs_drafts(){
    h_assert(j_n(qa_state,"chat_active")==7 && j_count(qw_panels())==6,"Wrong active tab or panel count");
    let i=0;while i<6{
        let panel=qw_id(qw_panels(),j_value(j_at(cs_ids,i)));let chat=j_need(panel,"chat");let expected=h_cat("draft-",h_int(i));
        if i==5{expected="typed into latest chat";}
        h_assert(!h_len(cj_text(chat,"notice")) && qa_is(chat,"draft",expected),"Input went to the wrong tab");
        let path=h_join(qa_data,h_cat3("sessions/",j_s(panel,"session_id"),"/session.json"));
        h_assert(qa_is(j_need(qa_load(path),"navigation"),"draft",expected),"Saved draft mismatch");i=i+1;
    }
}
fn cs_trace(log){
    let lines=qa_lines(log);let i=0;let tabs=0;let peak=0;
    while i<h_count(lines){
        let s=h_at(lines,i);if load8(s)==123{
            let row=c_json(s);if qa_is(row,"trace","ui-update"){
                if qa_is(row,"event","workspace_tab"){tabs=tabs+1;}
                let n=j_n(row,"queued_bytes");if n>peak{peak=n;}
            }
        }
        i=i+1;
    }
    h_assert(tabs==1,"Superseded tabs rendered");h_assert(peak<32768 && !h_has(log,"Too many pending desktop commands"),"Navigation commands backed up");return peak;
}
fn main(argc,argv){
    qa_begin(argc,argv);qa_headless();qa_profile(qa_dir("home"));qw_shell();
    h_assert(qa_arg("--out") && qa_arg("--package"),"Specify --package BUILD and --out NEW_DIRECTORY");
    cs_out=qa_out;qa_out=h_absolute(qa_opt("--package",""));h_mkdir(h_dir(cs_out));
    h_assert(!syscall(83,cs_out,448,0,0,0,0),"Select a new output directory");qa_data=cs_file("data");
    qa_events=j_array();qa_fixture=cs_file("fixture.json");h_save(qa_fixture,"[]");cs_seed();
    let session=qa_opt("--session",0);if session{qy_session(session,0);}else{h_setenv("FLEX_GUI_BACKEND","sdl2");}
    h_setenv("COLLIE_TRACE_UI","1");j_save(cs_file("events.json"),qa_events);
    let args=h_args(qa_bin("collie"),"--multi-chat","--run-ms","4000","--width","1280");qa_pair(args,"--height","800");
    qa_pair(args,"--data",qa_data);qa_pair(args,"--fixture",qa_fixture);qa_pair(args,"--events",cs_file("events.json"));
    qa_pair(args,"--dump-state",cs_file("state.json"));qa_pair(args,"--dump-layout",cs_file("layout.json"));qa_pair(args,"--dump-loop",cs_file("loop.json"));
    qa_pair(args,"--dump-window",cs_file("window.json"));qa_pair(args,"--capture",cs_file("capture.rgba"));
    let start=net_now();let p=h_spawn(args,"",0);let peak=0;
    while !h_pump(p,25){
        let rss=qy_rss(p);if rss>peak{peak=rss;}
        if net_now()-start>=12000 || peak>1073741824{qa_finish(p);qy_log(p,cs_out);h_die("Chat switch timeout or memory limit");}
    }
    let wall=net_now()-start;qy_log(p,cs_out);h_check(p,0,0);h_assert(wall<9000,"Chat switching starved shutdown");
    qa_state=qa_load(cs_file("state.json"));qa_rows=qa_load(cs_file("layout.json"));qa_layout=j_object();let i=0;
    while i<j_count(qa_rows){let row=j_at(qa_rows,i);j_set(qa_layout,j_s(row,"key"),row);i=i+1;}
    cs_drafts();let queued=cs_trace(h_err(p));qw_fresh();
    let win=qa_load(cs_file("window.json"));h_assert(!session || (qa_is(win,"backend","wayland") && !cj_int(win,"sdl_loaded")),"Unexpected backend");
    h_assert(qa_size(cs_file("capture.rgba"))==j_n(win,"pixel_width")*j_n(win,"pixel_height")*4,"Wrong capture size");
    let result=c_json("{\"passed\":true,\"requested_tab_switches\":120,\"applied_tab_switches\":1,\"latest_input_target\":7,\"preserved_drafts\":6,\"native_tree_matches_fresh\":true}");
    qa_str(result,"backend",j_s(win,"backend"));qy_seconds(result,"wall_seconds",wall);qa_num(result,"peak_rss_bytes",peak);qa_num(result,"max_queued_bytes",queued);
    j_save(cs_file("report.json"),result);qa_line(j_dump(result));return 0;
}
