// Project Collie's private process protocol into a deliberately small browser
// API. Never relay native packets, workspace paths or credential metadata.
import "access.flex";
import "../lib/threads.flex";
global wb_view=0;
global wb_run=0;
global wb_machine=0;
global wb_rev=1;
global wb_history=1;
global wb_edit=1;
global wb_pending=0;
global wb_notice=0;
global wb_menu=1;
global wb_seen=0;
global wb_loading=0;
global wb_version=0;
global wb_input_status=409;

fn wb_copy(dst,src,keys){
    let start=0;let i=0;
    while load8(keys+start){
        i=start;while load8(keys+i) && load8(keys+i)!=32{i=i+1;}
        let k=h_slice(keys+start,i-start);let v=cj_get(src,k);
        if v && j_kind(v)!=3 && j_kind(v)!=4{j_set(dst,k,v);}
        if !load8(keys+i){return dst;}start=i+1;
    }
    return dst;
}
fn wb_cards(cards){
    let dst=cj_array(wb_view,"cards");let i=0;
    while i<j_count(cards){
        let card=j_at(cards,i);let item=wb_copy(j_object(),card,"kind text local_stamp thread_id");
        sh_n(item,"id",j_count(dst)+1);j_push(dst,item);i=i+1;
    }
}
fn wb_sessions(list){
    let rows=j_array();let i=0;
    while i<j_count(list){
        let row=j_at(list,i);let id=cj_text(row,"id");
        if sh_valid(id,80) && h_find(id,".")<0{
            j_push(rows,wb_copy(j_object(),row,"id title updated empty"));
        }
        i=i+1;
    }
    j_set(wb_view,"sessions",rows);wb_menu=wb_menu+1;
}
fn wb_error(text){
    wb_notice=wb_notice+1;sh_s(wb_view,"notice",text);sh_n(wb_view,"notice_id",wb_notice);
    wb_pending=0;wb_rev=wb_rev+1;wb_edit=wb_edit+1;
}
fn wb_policy(patch,data){
    if cj_get(data,"permission_entries"){
        let names=j_object();let rows=sh_array(data,"permission_entries");let i=0;
        while i<j_count(rows){
            let row=j_at(rows,i);let key=cj_text(row,"key");i=i+1;
            if wb_can_ask(key){sh_s(names,key,cj_text(row,"title"));}
        }
        j_set(wb_view,"grant_names",names);
    }
    let policy=cj_get(data,"policy");let titles=cj_get(wb_view,"grant_names");
    if !policy || !titles{return 0;}
    let grants=j_array();let keys=j_value(titles);let i=0;
    while i<h_count(keys){
        let key=load64(h_at(keys,i));let value=cj_get(policy,key);i=i+1;
        if value && j_kind(value)==5{
            let row=sh_s(j_object(),"key",key);sh_s(row,"title",cj_text(titles,key));
            j_set(row,"allowed",value);j_push(grants,row);
        }
    }
    j_set(patch,"grants",grants);return 1;
}
fn wb_idle(){
    return !cj_int(wb_view,"task_active") && !cj_int(wb_view,"busy") && !cj_int(wb_view,"continuation") &&
        !cj_int(cj_get(wb_view,"permission_request"),"request_id");
}
fn wb_packet(packet){
    let kind=cj_text(packet,"action");let data=cj_get(packet,"data");
    if cj_get(packet,"version"){wb_version=cj_int(packet,"version");}
    if wb_seen && h_len(cj_text(data,"session_id")) && !h_equal(cj_text(wb_view,"session_id"),cj_text(data,"session_id")){
        wb_screen_clear();wb_loading=net_now();
    }
    // 'clear' and the next complete chat can arrive in separate pipe
    // reads. Publish that switch atomically, never a transient empty chat.
    if h_equal(kind,"clear"){
        wb_screen_clear();wb_loading=net_now();wb_edit=wb_edit+1;return 0;
    }
    if wb_loading || !wb_seen{
        if !h_equal(kind,"update") || !h_len(cj_text(data,"session_id")) || !cj_get(data,"cards"){return 0;}
        wb_view=j_object();wb_loading=0;wb_seen=1;
    }
    if h_equal(kind,"append"){
        wb_cards(sh_array(packet,"append_cards"));
    }else if h_equal(kind,"notice"){
        return wb_error(cj_text(packet,"text"));
    }else if h_equal(kind,"update") && data{
        let patch=wb_copy(j_object(),data,"session_id authenticated idle_summary_disabled busy reply_thread steer_id status stream continuation script_paused script_reason has_attachments box_available box_running box_manual box_starting box_error");
        if cj_get(data,"busy") && !cj_int(data,"busy"){sh_s(patch,"steer_id","");}
        wb_policy(patch,data);
        if cj_get(data,"box_running") && !cj_int(data,"box_running"){wb_screen_clear();}
        if cj_get(data,"account_busy"){sh_b(patch,"task_active",cj_int(data,"account_busy"));}
        if cj_get(data,"cards"){
            j_set(wb_view,"cards",j_array());wb_cards(sh_array(data,"cards"));wb_history=wb_history+1;
        }
        if cj_get(data,"sessions"){wb_sessions(sh_array(data,"sessions"));}
        if cj_get(data,"permission_request"){
            let ask=wb_copy(j_object(),cj_get(data,"permission_request"),"key title detail operation request_id");
            if cj_int(ask,"request_id"){sh_b(ask,"can_allow",wb_can_ask(cj_text(ask,"key")));}
            j_set(patch,"permission_request",ask);
        }
        if !j_count(patch) && !cj_get(data,"cards") && !cj_get(data,"sessions"){return 0;}
        if cj_get(data,"busy") || cj_get(data,"permission_request") || cj_get(data,"session_id") ||
            cj_get(data,"authenticated") || cj_get(data,"idle_summary_disabled") || cj_get(data,"policy") ||
            cj_get(data,"box_running") || cj_get(data,"box_manual") || cj_get(data,"box_starting") || cj_get(data,"box_error"){
            wb_pending=0;wb_edit=wb_edit+1;
        }
        sh_merge(wb_view,patch);
    }else{return 0;}
    wb_rev=wb_rev+1;return 0;
}
fn wb_snapshot(cursor){
    let out=sh_s(j_object(),"run",wb_run);sh_s(out,"machine",wb_machine);
    sh_n(out,"revision",wb_rev);sh_n(out,"edit",wb_edit);sh_n(out,"menu",wb_menu);sh_n(out,"history",wb_history);
    let same=h_equal(cj_text(cursor,"run"),wb_run);
    if !same || cj_int(cursor,"menu")!=wb_menu{j_set(out,"sessions",sh_array(wb_view,"sessions"));}
    let start=cj_int(cursor,"count");let cards=sh_array(wb_view,"cards");
    if !same || cj_int(cursor,"history")!=wb_history || start<0 || start>j_count(cards){start=0;}
    sh_n(out,"offset",start);let tail=j_array();
    while start<j_count(cards){j_push(tail,j_at(cards,start));start=start+1;}
    j_set(out,"cards",tail);
    let fields=wb_copy(j_object(),wb_view,"session_id authenticated idle_summary_disabled busy reply_thread status stream continuation script_paused script_reason notice notice_id box_available box_running box_manual box_starting box_error");
    let prompt=cj_get(wb_view,"permission_request");if prompt{j_set(fields,"permission_request",prompt);}
    // Keep the run identifier on the server. An edit is already bound to
    // this exact chat and version by wb_command.
    sh_b(fields,"can_steer",cj_int(wb_view,"busy") && h_len(cj_text(wb_view,"steer_id")) && !cj_int(prompt,"request_id"));
    j_set(fields,"grants",sh_array(wb_view,"grants"));sh_b(fields,"can_reset",wb_idle());
    sh_b(fields,"pending",wb_pending!=0);j_set(out,"state",fields);
    return out;
}
fn wb_can_ask(key){
    return h_len(key)>0 && !h_has(key,"|") &&
        h_has("|internet|files_read|files_write|db_read|db_write|history|workers|network|device_status|sensors|usb|",h_cat3("|",key,"|"));
}
fn wb_target(id){
    let rows=sh_array(wb_view,"sessions");let i=0;
    while i<j_count(rows){if h_equal(id,cj_text(j_at(rows,i),"id")){return 1;}i=i+1;}
    return 0;
}
// Only construct new host commands. A client cannot pass extra arguments or
// replay an earlier action after a turn, permission prompt or chat change.
fn wb_command(input){
    let session=cj_text(wb_view,"session_id");
    if wb_pending || wb_loading || !h_len(session) || !h_equal(cj_text(input,"run"),wb_run) ||
        !h_equal(cj_text(input,"session"),session) || cj_int(input,"edit")!=wb_edit{
        return sh_fail("The chat changed. Check the latest messages and try again.");
    }
    let action=cj_text(input,"action");let cmd=j_object();let busy=cj_int(wb_view,"busy");
    if h_equal(action,"cancel") && busy{return sh_s(cmd,"kind","cancel");}
    if h_equal(action,"box_stop") && (cj_int(wb_view,"box_running") || cj_int(wb_view,"box_starting")){return sh_s(cmd,"kind","box_stop");}
    if h_equal(action,"box_take") && cj_int(wb_view,"box_running") && !cj_int(wb_view,"box_manual"){return sh_s(cmd,"kind","box_take");}
    if h_equal(action,"permission"){
        let ask=cj_get(wb_view,"permission_request");let id=cj_int(ask,"request_id");
        let choice=cj_text(input,"choice");
        if !id || cj_int(input,"id")!=id || !h_equal(cj_text(ask,"key"),cj_text(input,"key")){
            return sh_fail("This permission request has ended.");
        }
        if h_equal(choice,"allow") && wb_can_ask(cj_text(ask,"key")){sh_b(cmd,"allowed",1);}
        else if h_equal(choice,"deny"){sh_b(cmd,"allowed",0);}
        else if h_equal(choice,"stop"){sh_b(cmd,"stop",1);}
        else{return sh_fail("That decision is unavailable in the web app.");}
        sh_n(cmd,"request_id",id);return sh_s(cmd,"kind","permission_decision");
    }
    if h_equal(action,"steer"){
        let run=cj_text(wb_view,"steer_id");let thread=cj_get(input,"thread");let text=h_trim(cj_text(input,"text"));
        if !busy || !h_len(run) || !thread || j_kind(thread)!=1 || j_value(thread)!=cj_int(wb_view,"reply_thread") ||
           cj_int(cj_get(wb_view,"permission_request"),"request_id"){return sh_fail("This reply cannot be steered right now.");}
        if !h_len(text) || h_len(text)>32000{return sh_fail("Send a message of up to 32,000 bytes.");}
        sh_s(cmd,"steer_id",run);sh_n(cmd,"thread_id",j_value(thread));sh_s(cmd,"text",text);
        return sh_s(cmd,"kind","steer");
    }
    if busy{return sh_fail("Finish or stop the active reply first.");}
    if h_equal(action,"idle_summary_setting"){
        let disabled=cj_get(input,"disabled");
        if !disabled || j_kind(disabled)!=5{return sh_fail("Invalid summary setting.");}
        j_set(cmd,"disabled",disabled);return sh_s(cmd,"kind",action);
    }
    if h_equal(action,"box_release") && cj_int(wb_view,"box_running") && cj_int(wb_view,"box_manual"){return sh_s(cmd,"kind","box_release");}
    if h_equal(action,"box_start") && !cj_int(wb_view,"continuation") && cj_int(wb_view,"box_available") && !cj_int(wb_view,"box_running") && !cj_int(wb_view,"box_starting"){return sh_s(cmd,"kind","box_start");}
    // A previous decision can only be moved back to Ask. New grants
    // require a live prompt emitted by the host for the exact operation.
    if h_equal(action,"ask_again") && wb_idle(){
        let grants=sh_array(wb_view,"grants");let key=cj_text(input,"key");let i=0;
        while i<j_count(grants){
            let grant=j_at(grants,i);i=i+1;
            if h_equal(key,cj_text(grant,"key")) && wb_can_ask(key){
                sh_s(cmd,"key",key);sh_s(cmd,"allowed","ask");return sh_s(cmd,"kind","permission");
            }
        }
        return sh_fail("This chat has no saved decision for that permission.");
    }
    if h_equal(action,"refresh_login"){return sh_s(cmd,"kind","refresh_account");}
    if h_equal(action,"new"){return sh_s(cmd,"kind","new_session");}
    if h_equal(action,"open") && wb_target(cj_text(input,"id")){
        sh_s(cmd,"id",cj_text(input,"id"));return sh_s(cmd,"kind","open_session");
    }
    if cj_int(wb_view,"continuation"){
        if h_equal(action,"resume"){return sh_s(cmd,"kind","resume_main");}
        if h_equal(action,"discard"){return sh_s(cmd,"kind","discard_script");}
        return sh_fail("Resume or discard the paused program first.");
    }
    if h_equal(action,"send"){
        if cj_int(wb_view,"has_attachments"){return sh_fail("Remove or send the pending desktop attachment first.");}
        if !cj_int(wb_view,"authenticated"){return sh_fail("Sign in to Codex on the host computer first.");}
        let text=cj_text(input,"text");let thread=cj_int(input,"thread");
        if !h_len(h_trim(text)) || h_len(text)>32000{return sh_fail("Send a message of up to 32,000 bytes.");}
        if !cj_get(input,"thread") || j_kind(cj_get(input,"thread"))!=1 ||
            (thread && !thread_parent(sh_array(wb_view,"cards"),thread)){return sh_fail("That thread is unavailable.");}
        sh_s(cmd,"text",text);sh_n(cmd,"thread_id",thread);return sh_s(cmd,"kind","submit");
    }
    return sh_fail("Unsupported web action.");
}
fn wb_screen_input(input){
    wb_input_status=409;
    if wb_loading || !h_equal(cj_text(input,"run"),wb_run) ||
       !h_equal(cj_text(input,"session"),cj_text(wb_view,"session_id")) ||
       !cj_int(wb_view,"box_running") || !cj_int(wb_view,"box_manual"){
        return sh_fail("Take control of the browser first.");
    }
    wb_input_status=400;
    let op_v=cj_get(input,"op");let a_v=cj_get(input,"a");let b_v=cj_get(input,"b");let t_v=cj_get(input,"text");
    if !op_v || j_kind(op_v)!=1 || (a_v && j_kind(a_v)!=1) || (b_v && j_kind(b_v)!=1) || (t_v && j_kind(t_v)!=2){
        return sh_fail("Invalid screen input.");
    }
    let op=cj_int(input,"op");let a=cj_int(input,"a");let b=cj_int(input,"b");let text=cj_text(input,"text");
    let n=h_len(text);
    if op==1 || op==2{
        if a<0 || a>=960 || b<0 || b>=540 || (op==1 && n) || (op==2 && n && !h_equal(text,"right")){
            return sh_fail("Invalid pointer input.");
        }
    }else if op==3{
        if !a || a< -12 || a>12 || b || n{return sh_fail("Invalid scroll input.");}
    }else if op==4{
        if a || b || n<1 || n>32{return sh_fail("Invalid key input.");}
        let i=0;while i<n{
            let c=load8(text+i);
            if !((c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122) || c==43 || c==95){
                return sh_fail("Invalid key name.");
            }
            i=i+1;
        }
    }else if op==5{
        if a || b || n<1 || n>512{return sh_fail("Invalid text input.");}
        let i=0;while i<n{
            let c=load8(text+i);if c<32 || c>126{return sh_fail("Only printable ASCII text is supported.");}i=i+1;
        }
    }else{return sh_fail("Unsupported screen input.");}
    let cmd=sh_s(j_object(),"kind","box_input");
    sh_n(cmd,"op",op);sh_n(cmd,"a",a);sh_n(cmd,"b",b);sh_s(cmd,"text",text);
    return cmd;
}
