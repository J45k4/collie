// Desktop-only app. Live shells belong to the window, outside the persisted
// workspace tree and chat history. Chat can show a shell with permission.
import "model.flex";
fn term_open(){return cu_desktop() && h_equal(cu_s("mini_open"),"terminal");}
fn term_width(){
    let width=cu_main_width();
    if width<710{return width;}
    return mini_wide_width(width);
}
fn term_session(state,id){
    let rows=cu_array(state,"terminal_sessions");let i=0;
    while i<j_count(rows){let p=j_at(rows,i);if cj_int(p,"id")==id{return p;}i=i+1;}
    return 0;
}
fn term_selected(){return term_session(cu_state,cu_n("terminal_id"));}
fn term_reset(){
    cu_int("terminal_picker",0);cu_int("terminal_confirm",0);cu_set("terminal_error","");return 0;
}
fn term_focus(p){
    term_reset();let id=cj_int(p,"id");cu_int("terminal_id",id);
    let command=cu_command("none");
    if p{j_set(command,"focus_key",j_string(cu_k("terminal-screen-",id)));}
    return command;
}
fn term_new(){
    let rows=cu_a("terminal_sessions");term_reset();
    if j_count(rows)>=8{cu_set("terminal_error","Eight shells are open. End a shell before starting another.");return cu_command("none");}
    if !h_len(cu_s("project_path")) || cu_session_loading(){cu_set("terminal_error","Wait for the project to open, then choose New shell.");return cu_command("none");}
    let id=cu_n("terminal_next")+1;cu_int("terminal_next",id);
    let p=j_object();j_set(p,"id",j_int(id));j_set(p,"output",j_string("Starting shell…"));
    j_set(p,"project_path",j_string(cu_s("project_path")));j_set(p,"chat_session",j_string(cu_s("session_id")));
    j_push(rows,p);j_set(cu_state,"terminal_sessions",rows);term_focus(p);
    return cws_effect("workspace_terminal_start",p);
}
fn term_launch(){
    cu_set("mini_open","terminal");cu_int("workspace_drawer",0);
    let p=term_selected();
    if p && h_equal(cj_text(p,"project_path"),cu_s("project_path")){return term_focus(p);}
    let rows=cu_a("terminal_sessions");let i=j_count(rows);
    while i>0{
        i=i-1;p=j_at(rows,i);
        if h_equal(cj_text(p,"project_path"),cu_s("project_path")){return term_focus(p);}
    }
    return term_new();
}
fn term_hide(){
    term_reset();aw_forget();cu_set("mini_open","");
    let command=cu_command("none");j_set(command,"focus_key",j_string(cws_focus_key(cws_focused())));return command;
}
fn term_end(p){
    let rows=cu_a("terminal_sessions");let kept=j_array();let i=0;
    while i<j_count(rows){let row=j_at(rows,i);if row!=p{j_push(kept,row);}i=i+1;}
    j_set(cu_state,"terminal_sessions",kept);
    let command=cws_effect("workspace_terminal_close",p);let after=0;
    if j_count(kept){after=term_focus(j_at(kept,j_count(kept)-1));}
    else{cu_int("terminal_id",0);after=term_hide();}
    let focus=j_get(after,"focus_key");if focus{j_set(command,"focus_key",focus);}return command;
}
fn term_event(action,id){
    if h_equal(action,"terminal_toggle"){
        if cu_n("workspace_close") || cu_n("workspace_menu"){return cu_command("none");}
        if term_open(){return term_hide();}
        return mini_launch("terminal");
    }
    let p=term_selected();
    if !term_open() || !h_equal(cu_s("page"),"chat"){return cu_command("none");}
    if h_equal(action,"terminal_new"){return term_new();}
    if h_equal(action,"terminal_pick"){cu_int("terminal_picker",!cu_n("terminal_picker"));cu_int("terminal_confirm",0);return cu_command("none");}
    if h_equal(action,"terminal_select"){let selected=term_session(cu_state,id);if selected{return term_focus(selected);}}
    if !p || id!=cj_int(p,"id"){return cu_command("none");}
    if h_equal(action,"terminal_focus") || h_equal(action,"terminal_cancel"){return term_focus(p);}
    if h_equal(action,"terminal_end"){
        if cj_int(p,"exited") || cu_n("terminal_confirm")==id{return term_end(p);}
        cu_int("terminal_picker",0);cu_int("terminal_confirm",id);
    }
    return cu_command("none");
}
fn term_update(data){
    let rows=cu_array(data,"workspace_terminals");let i=0;
    while i<j_count(rows){
        let snapshot=j_at(rows,i);let p=term_session(cu_state,cj_int(snapshot,"id"));
        if p && h_equal(cj_text(data,"workspace_root"),cj_text(p,"project_path")){cu_merge(p,snapshot);}
        i=i+1;
    }
    return 0;
}
fn term_label(p){
    let name=cu_k("Shell ",cj_int(p,"id"));if cj_int(p,"exited"){return m_cat(name," · Exited");}return name;
}
fn term_end_label(p){if cj_int(p,"exited"){return "Close";}return "End shell";}
fn term_tint(p){if cj_int(p,"id")==cu_n("terminal_id"){return "#253a31";}return "#1a252c";}
fn term_path(p){
    let path=cj_text(p,"project_path");let available=term_width()-146;
    if j_count(cu_a("terminal_sessions"))>1 || cj_int(p,"exited"){available=available-122;}
    let n=available/8;if n<7{n=7;}let at=h_len(path)-n;
    if at<=0{return path;}
    // Prefer a complete path component to an arbitrary cut inside a name.
    let slash=h_find(path+at,"/");if slash>=0 && slash<n-3{at=at+slash;}
    while (load8(path+at)&192)==128{at=at+1;}
    return m_cat("…",path+at);
}
view term_icon(name){
    image(name,source:"resource:collie/terminal",width:24,height:24);
}
view term_screen(){
    let p=term_selected();let id=cu_n("terminal_id");let rows=cu_a("terminal_sessions");
    column("terminal-app",weight:1,background:"#0c1115"){
        row("terminal-toolbar",gap:12,padding_x:16,padding_y:6,background:"#162027"){
            if j_count(rows)>1{
                button("terminal-picker",text:m_cat(term_label(p),"  ▾"),description:"Switch shells",action:"terminal_pick",min_height:36,padding_x:10,align:"center",background:"#29373e",color:"#e1ebe5",radius:9,size:13);
            }else{
                if cj_int(p,"exited"){text("terminal-label",text:"Exited",font:"medium",size:13,color:"#d7e6db");}
            }
            text("terminal-cwd",text:term_path(p),description:cj_text(p,"project_path"),weight:1,max_lines:1,color:"#b1c2cb",size:14);
            if p && !cu_n("terminal_confirm"){
                button("terminal-end",text:term_end_label(p),action:"terminal_end",action_id:id,min_height:36,padding_x:8,size:14,color:"#f3b4ae",radius:8,align:"center");
            }
        }
        if cu_n("terminal_picker"){
            scroll("terminal-picker-list",height:term_list_height()){
                column("terminal-choices",padding:8,gap:4,background:"#11191e"){
                    each shell in cu_items(rows){
                        row(cu_k("terminal-select-",cj_int(shell,"id")),action:"terminal_select",action_id:cj_int(shell,"id"),min_height:42,padding_x:10,gap:12,background:term_tint(shell),radius:8){
                            text(cu_k("terminal-name-",cj_int(shell,"id")),text:term_label(shell),size:13,color:"#e1ebe5");
                            text(cu_k("terminal-path-",cj_int(shell,"id")),text:cj_text(shell,"project_path"),weight:1,max_lines:1,size:12,color:"#a6b8bf");
                        }
                    }
                }
            }
        }
        if cu_n("terminal_confirm"){
            column("terminal-end-confirm",padding:12,gap:6,background:"#2c2528"){
                text("terminal-confirm-text",text:"End this shell and stop its running jobs?",color:"#edf2ed",size:14);
                row("terminal-confirm-actions",gap:10){
                    button("terminal-cancel",text:"Keep running",action:"terminal_cancel",action_id:id,min_height:38,padding_x:12,color:"#dce6e1",size:13);
                    button("terminal-confirm",text:"End shell",action:"terminal_end",action_id:id,min_height:38,padding_x:12,color:"#ffbab4",background:"#473035",radius:9,size:13);
                }
            }
        }
        if h_len(cu_s("terminal_error")){text("terminal-error",text:cu_s("terminal_error"),padding:12,color:"#ffbab4",size:14);}
        if p{
            column(cu_k("terminal-body-",id),weight:1,action:"terminal_focus",action_id:id){
                scroll(cu_k("terminal-scroll-",id),weight:1,follow:1,scrollbar_width:7){
                    text(cu_k("terminal-screen-",id),text:cj_text(p,"output"),runs:j_dump(cu_array(p,"runs")),vertical_align:"start",wrap:0,font:"monospace",size:14,line_height:2,padding:14,selectable:1,color:"#d5ded9",min_height:80);
                }
            }
        }
    }
}
fn term_list_height(){
    let n=12+j_count(cu_a("terminal_sessions"))*46;
    let limit=cu_n("viewport_height")/3;if n>limit && limit>0{n=limit;}return n;
}
