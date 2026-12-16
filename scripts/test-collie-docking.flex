// Upgrade legacy terminal panels and exercise nested file and chat docking.
import "lib/qa-workspace.flex";
fn dock_run(name){
    qw_replay(h_cat("docking-",name),55);qw_fresh();let i=0;
    while i<j_count(qa_rows){
        let k=j_s(j_at(qa_rows,i),"key");
        if h_starts(k,"workspace-group-") && qw_number(k+h_len("workspace-group-")){
            h_assert(qa_x(k)>=qa_x("desktop-main") && qa_y(k)>=28 && qa_right(k)<=qa_right("desktop-main") && qa_bottom(k)<=qa_h("desktop-main"),h_cat("Group outside workspace in ",name));
        }
        i=i+1;
    }
    qa_pass(name);
}
fn dock_seed(){
    qa_select("docking");let seed=c_json("{\"navigation\":{\"workspace_mode\":1,\"page\":\"chat\",\"sidebar_collapsed\":1}}");
    let project=h_join(qa_session("docking",seed),"files");h_save(h_join(project,"notes.txt"),"notes\n");h_save(h_join(project,"other.txt"),"other\n");
    let ws=c_json("{\"version\":1,\"workspace_mode\":true,\"next\":9,\"focused\":6}");
    let panels=qa_one(c_json("{\"id\":1,\"kind\":\"chat\",\"title\":\"Chat\",\"session_id\":\"docking\"}"));
    let file=c_json("{\"id\":3,\"kind\":\"file\",\"title\":\"notes.txt\",\"path\":\"notes.txt\",\"chat_session\":\"docking\",\"dirty\":true}");
    qa_str(file,"project_path",project);qa_str(file,"text","unsaved notes\n");qa_str(file,"saved","notes\n");j_push(panels,file);
    j_push(panels,c_json("{\"id\":6,\"kind\":\"terminal\",\"title\":\"Terminal\"}"));
    j_push(panels,c_json("{\"id\":7,\"kind\":\"terminal\",\"title\":\"Terminal\",\"hidden\":true}"));j_set(ws,"panels",panels);
    let first=c_json("{\"id\":5,\"axis\":\"column\",\"ratio\":680,\"first\":{\"id\":2,\"tabs\":[1],\"active\":1},\"second\":{\"id\":4,\"tabs\":[3],\"active\":3}}");
    let root=c_json("{\"id\":9,\"axis\":\"column\",\"ratio\":720,\"second\":{\"id\":8,\"tabs\":[6],\"active\":6}}");
    j_set(ws,"root",j_set(root,"first",first));j_save(qw_layout(),ws);dock_run("bottom");
    let active=j_n(qw_ws(),"focused");let rows=qw_panels();
    h_assert(j_count(rows)==2 && j_n(j_at(rows,0),"id")==1 && j_n(j_at(rows,1),"id")==3 && (active==1 || active==3),"Failed to remove legacy terminal panels");
    h_assert(j_n(qw_root(),"ratio")==680 && qa_is(qw_root(),"axis","column") && !j_count(cj_array(qa_state,"terminal_sessions")),"Unexpected terminal or split");
    let i=0;while i<j_count(qa_rows){h_assert(!qa_has(j_at(qa_rows,i),"key","terminal"),"Terminal reopened on migration");i=i+1;}
}
fn dock_drag(name,panel,target,edge){
    let tab=h_cat("workspace-tab-",h_int(panel));let group=h_cat("workspace-group-",h_int(qw_group(target)));
    let x=qa_center_x(group);let y=qa_center_y(group);
    if h_equal(edge,"left"){x=qa_x(group)+20;}else if h_equal(edge,"right"){x=qa_right(group)-20;}
    else if h_equal(edge,"above"){y=qa_y(group)+45;}else if h_equal(edge,"below"){y=qa_bottom(group)-20;}
    else if h_equal(edge,"join"){y=qa_y(group)+15;}
    qw_drag(160,qa_x(tab)+10,qa_y(tab)+15,x,y);dock_run(name);
}
fn main(argc,argv){
    qa_gui(argc,argv,1330,1880);qw_shell();dock_seed();
    dock_drag("bottom-to-right",3,1,"right");let body=h_cat("workspace-group-body-",h_int(qw_group(3)));
    h_assert(qa_is(qw_root(),"axis","row") && qa_x(body)>qa_x("chat") && qa_y(body)==62 && qa_y("chat")==62,"Bad horizontal split");
    let editor=qw_id(qw_panels(),3);h_assert(cj_int(editor,"dirty") && qa_is(editor,"text","unsaved notes\n"),"Lost editor changes");
    dock_drag("right-to-below",3,1,"below");dock_drag("below-to-left",3,1,"left");dock_drag("left-to-above",3,1,"above");
    dock_drag("above-to-joined",3,1,"join");let tabs=j_need(qw_root(),"tabs");
    h_assert(!j_get(qw_root(),"first") && j_count(tabs)==2 && qw_has(tabs,1) && qw_has(tabs,3),"Tab join failed");
    dock_drag("chat-out-of-editor-group",1,3,"right");dock_drag("chat-joined-back",1,3,"join");
    qw_tab(100,3);dock_run("editor-active");qa_click(100,"workspace-toggle-sidebar","desktop_sidebar");
    qa_click_id(220,"workspace-side-files","workspace_side",1);dock_run("files");qw_open(100,qw_file_index("other.txt"));dock_run("second-file");
    let second=j_n(qw_file("other.txt"),"id");dock_drag("second-file-right",second,3,"right");dock_drag("chat-below-nested-editors",1,second,"below");
    let active=j_n(qw_ws(),"focused");qa_click_id(100,h_cat("workspace-panel-menu-",h_int(qw_group(active))),"workspace_panel_menu",active);
    qa_click(180,"workspace-reset","workspace_reset");dock_run("reset-after-repeated-docking");
    h_assert(!j_get(qw_root(),"first"),"Reset retained split");dock_run("restart-after-reset");qa_report("docking");return 0;
}
