// File editor, split views, terminal and Git against a private working tree.
import "lib/qa-workspace.flex";
global ws_project=0;
global ws_source=0;
global ws_script=0;
global ws_id=0;
fn ws_seed(){
    ws_project=qa_dir("project");h_mkdir(h_join(ws_project,"src"));ws_source=h_join(ws_project,"src/main.flex");
    h_save(ws_source,"fn main(){\n    return 42;\n}\n");let notes=h_join(ws_project,"notes.txt");h_save(notes,"original notes\n");
    ws_script=h_join(ws_project,"run.sh");h_save(ws_script,"#!/bin/sh\necho original\n");h_assert(!syscall(90,ws_script,493,0,0,0,0),"chmod failed");
    h_ok(h_args("git","init","-q",ws_project,0,0));
    let args=h_args("git","-C",ws_project,"add","src/main.flex","notes.txt");h_add(args,"run.sh");h_ok(args);
    args=h_args("git","-C",ws_project,"-c","user.name=Fixture","-c");
    qa_append(args,h_args("user.email=fixture@localhost","-c","core.hooksPath=/dev/null","commit","-qm","Fixture baseline"));h_ok(args);
    h_save(notes,"changed on disk\n");qa_select("conversation");
    qa_session("conversation",c_json("{\"project_id\":\"project\",\"messages\":[],\"cards\":[],\"navigation\":{\"workspace_mode\":1}}"));
    let meta=qa_str(c_json("{\"id\":\"project\",\"name\":\"Workspace fixture\"}"),"path",ws_project);
    j_save(h_join(qa_data,"projects.json"),qa_one(meta));
}
fn ws_run(name){qw_replay(h_cat("workspace-",name),90);}
fn ws_text(text){h_assert(qa_is(qw_file("src/main.flex"),"text",text),"Unexpected file buffer");}
fn ws_replace(text){qw_tab(80,ws_id);qa_key(130,4,64);qw_type(170,text);}
fn ws_edit(){
    qw_replay("workspace-welcome",25);h_assert(qa_y("composer")>700,"Composer is not at bottom");
    qa_shows("workspace-side-threads workspace-side-files workspace-side-git");qa_hides("workspace-side-chats desktop-new");
    qa_pass("One chat, composer, Threads, Files and Git");
    qw_side(80,"files",1);ws_run("files");let src=qa_find(j_need(qa_state,"workspace_files"),"path","src");
    h_assert(cj_int(src,"directory"),"Missing src directory");qw_open(80,j_n(src,"index"));ws_run("expanded");
    qw_open(80,qw_file_index("src/main.flex"));ws_run("editor");let doc=qw_file("src/main.flex");ws_id=j_n(doc,"id");
    h_assert(h_starts(j_s(doc,"text"),"fn main"),"Wrong initial buffer");qa_focused(h_cat("workspace-editor-",h_int(ws_id)));
    qa_pass("Project tree expands and opens a file buffer");
    ws_replace("fn main(){");qa_key(220,40,0);qw_type(270,"return 12;");qa_key(320,43,0);ws_run("indent");ws_text("fn main(){\n    return 12;    ");
    qa_pass("Enter retains indentation and Tab inserts spaces");
    let replacement="fn main(){\n    return 73;\n}\n";ws_replace(replacement);qa_key(230,22,64);ws_run("save");
    h_assert(h_equal(h_read(ws_source),replacement) && !cj_int(qw_file("src/main.flex"),"dirty"),"Ctrl+S did not save");qa_pass("Ctrl+S writes the project file");
    ws_replace("temporary");qa_key(240,29,64);ws_run("undo");ws_text(replacement);
    qw_tab(80,ws_id);qa_key(140,28,64);ws_run("redo");ws_text("temporary");qa_pass("Undo and redo persist across restart");
    ws_replace(replacement);qw_close(240,ws_id);ws_run("unsaved");
    if !qw_file("src/main.flex"){qw_open(80,qw_file_index("src/main.flex"));ws_run("reopen");ws_id=j_n(qw_file("src/main.flex"),"id");}
    ws_replace("unsaved draft\n");qw_close(240,ws_id);ws_run("dirty-close");qa_shows("workspace-close-dialog");
    h_assert(j_n(qa_state,"workspace_close")==ws_id,"Wrong close prompt");ws_run("keep-editing");ws_text("unsaved draft\n");
    qa_pass("Dirty close requires a choice and restart preserves the buffer");
}
fn ws_split(){
    let tab=h_cat("workspace-tab-",h_int(ws_id));let target=h_cat("workspace-group-",h_int(qw_group(ws_id)));
    qw_drag(100,qa_x(tab)+10,qa_y(tab)+15,qa_right(target)-25,qa_center_y(target));ws_run("docked");ws_text("unsaved draft\n");
    h_assert(qa_is(qw_root(),"axis","row") && qa_x(h_cat("workspace-editor-",h_int(ws_id)))>qa_x("chat"),"Tab drag missed side split");
    qa_pass("Tab drag preserves dirty file in a side split");
    let divider=h_cat("workspace-divider-",h_int(j_n(qw_root(),"id")));let x=qa_x(divider)+2;let y=qa_y(divider)+100;
    qw_drag(100,x,y,x-100,y);ws_run("resize");h_assert(j_n(qw_root(),"ratio")<500,"Divider did not move");qa_pass("Native divider drag resizes the split");
}
fn ws_term(name){
    qw_replay(h_cat("workspace-",name),110);return j_at(j_need(qa_state,"terminal_sessions"),0);
}
fn ws_terminal(){
    let split=qw_root();qa_key(120,13,64);qw_type(350,"printf 'PTY_MARKER\\n'; pwd\n");let term=ws_term("terminal");ws_text("unsaved draft\n");
    h_assert(qa_is(qa_state,"mini_open","terminal") && qa_same(qw_root(),split) && !qa_find(qw_panels(),"kind","terminal") && qa_x("terminal-app")>qa_x("workspace-body"),"Terminal changed workspace");
    qa_focused(h_cat("terminal-screen-",h_int(j_n(term,"id"))));
    h_assert(qa_has(term,"output","PTY_MARKER") && h_has(h_replace(j_s(term,"output"),"\n",""),ws_project) && j_n(term,"cols")>20 && j_n(term,"rows")>=3,"Wrong PTY output, size or working directory");
    qa_pass("Ctrl+J opens a real PTY in the project directory");
    qa_key(80,13,64);qw_type(200,"sleep 0.4; printf 'BACKGROUND_DONE\\n'\n");qa_key(280,13,64);qa_key(950,13,64);
    h_assert(qa_has(ws_term("terminal-hidden-job"),"output","\nBACKGROUND_DONE\n"),"Hidden job lost");qa_pass("Hidden shell and job survive reopening");
    qa_key(80,13,64);qw_type(200,"sleep 10\n");qa_key(350,6,64);qw_type(500,"printf '\\033[31mRED\\033[0m\\n'; stty size\n");
    term=ws_term("terminal-control");h_assert(qa_has(term,"output","RED") && qa_find(j_need(term,"runs"),"color","#e06c75") && !cj_int(term,"exited"),"Terminal interrupt or ANSI color failed");
    qa_pass("Ctrl+C interrupts the foreground job and ANSI color renders");
}
fn ws_conflict(){
    qw_side(100,"git",2);ws_run("git");let idx=j_n(qa_find(j_need(qa_state,"workspace_changes"),"path","notes.txt"),"index");
    qa_click_id(100,h_cat("workspace-change-",h_int(idx)),"workspace_diff",idx);ws_run("diff");
    let diff=qa_find(qw_panels(),"kind","diff");h_assert(qa_is(diff,"path","notes.txt") && qa_has(diff,"text","+changed on disk"),"Git diff missing");
    qa_pass("Git status and unified diff");
    h_save(ws_source,"external change\n");qw_tab(80,ws_id);qa_key(180,22,64);ws_run("conflict");ws_text("unsaved draft\n");
    h_assert(h_equal(h_read(ws_source),"external change\n") && qa_has(qa_state,"workspace_error","changed on disk"),"Save overwrote an external change");qa_pass("External changes preserve both versions");
    qw_tab(80,ws_id);qa_key(140,9,64);let id=h_int(ws_id);
    qa_str(qa_action(200,h_cat("workspace-find-input-",id),"workspace_find_query",ws_id,"change"),"value","draft");
    qa_click_id(260,h_cat("workspace-find-next-",id),"workspace_find_next",ws_id);ws_run("find");let editor=qa_box(h_cat("workspace-editor-",id));
    h_assert(j_n(editor,"anchor")==8 && j_n(editor,"caret")==13,"Unexpected selection");qa_pass("Ctrl+F selects the match");
    qa_click_id(80,h_cat("workspace-panel-menu-",h_int(qw_group(ws_id))),"workspace_panel_menu",ws_id);
    qa_click_id(160,"workspace-move-left","workspace_move",1);ws_run("move-menu");ws_text("unsaved draft\n");
    h_assert(qa_same(j_need(j_need(qw_root(),"first"),"tabs"),qa_one(j_int(ws_id))),"Wrong tab group");qa_pass("Move controls reposition an existing split");
    qa_width=560;qa_height=700;qa_click_id(100,"workspace-toolbar-files","workspace_side",1);ws_run("narrow-files");qa_shows("workspace-drawer-overlay workspace-tree");
    qa_click_id(100,"workspace-toolbar-git","workspace_side",2);ws_run("narrow-git");qa_shows("workspace-drawer-overlay workspace-git");
    qa_key(80,41,0);ws_run("narrow-return");qa_shows("workspace-group-0");qa_hides("workspace-drawer-overlay");ws_text("unsaved draft\n");
    qa_width=1440;qa_height=960;qa_pass("Narrow views keep panels and expose dismissible Files and Git drawers");
}
fn ws_close(){
    qw_side(80,"files",1);ws_run("executable-files");qw_open(80,qw_file_index("run.sh"));ws_run("executable-editor");
    let id=j_n(qw_file("run.sh"),"id");let updated="#!/bin/sh\necho changed\n";qw_tab(80,id);qa_key(140,4,64);qw_type(180,updated);
    qw_close(240,id);qa_click(310,"workspace-close-save","workspace_close_save");ws_run("save-close");
    h_assert(h_equal(h_read(ws_script),updated) && !qw_file("run.sh"),"Save and close failed");qa_pass("Save and close removes the tab after writing");
    qw_side(80,"files",1);ws_run("middle-open");qw_open(80,qw_file_index("run.sh"));qw_tab(180,1);ws_run("middle-inactive");
    id=j_n(qw_file("run.sh"),"id");let previous=qw_panels();qw_middle(80,id);ws_run("middle-clean");
    h_assert(!qw_id(qw_panels(),id) && j_count(qw_panels())+1==j_count(previous) && h_equal(h_read(ws_script),updated),"Clean tab close changed file");
    let i=0;while i<j_count(qw_panels()){h_assert(qw_id(previous,j_n(j_at(qw_panels(),i),"id")),"Unexpected panel");i=i+1;}
    qa_pass("Middle click closes exactly one inactive clean tab");
    let disk=h_read(ws_source);qw_middle(80,ws_id);let events=qa_events;ws_run("middle-dirty");qa_shows("workspace-close-dialog");ws_text("unsaved draft\n");
    h_assert(cj_int(qa_state,"workspace_close")==ws_id && h_equal(h_read(ws_source),disk),"Dirty middle click changed disk");
    qa_events=events;qa_click(180,"workspace-close-cancel","workspace_close_cancel");ws_run("middle-cancel");
    h_assert(!cj_int(qa_state,"workspace_close") && cj_int(qw_file("src/main.flex"),"dirty"),"Cancel lost changes");
    qa_pass("Dirty middle click opens the normal close prompt and Cancel preserves changes");
    qw_middle(80,1);ws_run("middle-last-chat");let count=0;i=0;
    while i<j_count(qw_panels()){if qa_is(j_at(qw_panels(),i),"kind","chat"){count=count+1;}i=i+1;}
    h_assert(count==1,"Final chat closed");qa_pass("Middle click preserves the final chat");
    h_assert((load64(qa_stat(ws_script)+24)&511)==493,"Executable mode lost");let entries=h_entries(ws_project);i=0;
    while i<h_count(entries){h_assert(!h_starts(h_at(entries,i),".collie-"),"Workspace left a temporary file");i=i+1;}
    qa_pass("Workspace operations preserve project permissions and leave no temporary files");
}
fn main(argc,argv){
    qa_gui(argc,argv,1440,960);qw_shell();ws_seed();ws_edit();ws_split();ws_terminal();ws_conflict();ws_close();
    qa_report("workspace");return 0;
}
