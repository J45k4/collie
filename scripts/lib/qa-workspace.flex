// Compare incremental renderer results with an independent, complete render.
import "qa-desktop.flex";
fn qw_visit(nodes,node){
    if cj_int(node,"hidden"){return 0;}
    j_set(nodes,j_s(node,"key"),node);let kids=j_get(node,"children");
    if kids{let i=0;while i<j_count(kids){qw_visit(nodes,j_at(kids,i));i=i+1;}}
    return 0;
}
fn qw_fresh(){
    let mark=h_mark();let request=j_set(c_json("{\"action\":\"update\",\"reset\":true}"),"state",qa_state);
    let p=h_check(h_wait(h_spawn(h_args(qa_bin("ui-host"),0,0,0,0,0),j_dump(request),0)),0,0);
    let ops=j_need(c_json(h_out(p)),"ops");let nodes=j_object();let i=0;
    while i<j_count(ops){
        let op=j_at(ops,i);h_assert(qa_is(op,"op","insert"),"Fresh tree should contain only inserts");
        qw_visit(nodes,j_need(op,"node"));i=i+1;
    }
    i=0;while i<j_count(qa_rows){
        let key=j_s(j_at(qa_rows,i),"key");h_assert(j_get(nodes,key),h_cat("Stale renderer widget ",key));i=i+1;
    }
    let entries=j_value(nodes);i=0;
    while i<h_count(entries){let key=load64(h_at(entries,i));h_assert(qa_visible(key),h_cat("Missing renderer widget ",key));i=i+1;}
    h_reset(mark);
}
fn qw_replay(name,frames){
    if !qa_capture{qa_capture=qa_out;}qa_replay(name,frames);
    j_save(qa_bin(h_cat(name,"-state.json")),qa_state);j_save(qa_bin(h_cat(name,"-layout.json")),qa_rows);
}
fn qw_shell(){h_setenv("SHELL","/bin/sh");h_setenv("ENV","/dev/null");}
fn qw_ws(){return j_need(qa_state,"workspace");}
fn qw_root(){return j_need(qw_ws(),"root");}
fn qw_panels(){return j_need(qw_ws(),"panels");}
fn qw_has(tabs,id){
    let i=0;while i<j_count(tabs){if j_value(j_at(tabs,i))==id{return 1;}i=i+1;}return 0;
}
fn qw_owner(node,panel){
    if j_get(node,"first"){
        let left=qw_owner(j_need(node,"first"),panel);if left{return left;}
        return qw_owner(j_need(node,"second"),panel);
    }
    if qw_has(j_need(node,"tabs"),panel){return node;}return 0;
}
fn qw_group(panel){return j_n(qw_owner(qw_root(),panel),"id");}
fn qw_tab(at,id){qa_click_id(at,h_cat("workspace-tab-",h_int(id)),"workspace_tab",id);}
fn qw_id(rows,id){
    let i=0;while i<j_count(rows){let row=j_at(rows,i);if cj_int(row,"id")==id{return row;}i=i+1;}
    return 0;
}
fn qw_file(path){return qa_find(qw_panels(),"path",path);}
fn qw_file_index(path){return j_n(qa_find(j_need(qa_state,"workspace_files"),"path",path),"index");}
fn qw_open(at,id){qa_click_id(at,h_cat("workspace-file-",h_int(id)),"workspace_file",id);}
fn qw_layout(){let dir=h_join(qa_data,"workspaces");h_mkdir(dir);return h_join(dir,"desktop.json");}
fn qw_number(s){
    if !s || !load8(s){return 0;}let i=0;while load8(s+i){if load8(s+i)<48 || load8(s+i)>57{return 0;}i=i+1;}
    return 1;
}
fn qw_drag(at,x,y,tx,ty){
    qa_mouse(at,1025,1,x,y);qa_move(at+70,tx,ty);qa_mouse(at+140,1026,1,tx,ty);
}

fn qw_type(at,text){
    let i=0;let start=0;
    while load8(text+i){
        i=i+1;
        if i-start>=24 && (load8(text+i)&192)!=128{
            qa_type(at,h_slice(text+start,i-start));at=at+2;start=i;
        }
    }
    if i>start{qa_type(at,text+start);}
}
fn qw_close(at,id){qa_click_id(at,h_cat("workspace-tab-close-",h_int(id)),"workspace_close",id);}
fn qw_side(at,name,id){qa_click_id(at,h_cat("workspace-side-",name),"workspace_side",id);}
fn qw_middle(at,id){
    let tab=h_cat("workspace-tab-",h_int(id));let x=qa_center_x(tab);let y=qa_center_y(tab);
    qa_mouse(at,1025,2,x,y);qa_mouse(at+30,1026,2,x,y);
}
