// Shared UI state helpers. Native hosts pass facts; events and effects live here.
import "permissions.flex";
import "../lib/login.flex";
import "../lib/chat-model.flex";
import "../flexscript/libs/ui/markdown-cache.flex";
global cu_state=0;
global cu_previews=0;
global cu_copies=0;
global cu_entries_all=0;
global cu_entries_matches=0;
fn cu_s(key){return cj_text(cu_state,key);}
fn cu_n(key){return cj_int(cu_state,key);}
fn cu_desktop(){return h_equal(cu_s("platform"),"linux");}
// Selection identifies the saved account. Expiry and refresh capability
// determine whether the user actually needs to sign in again.
fn cu_login_expired(entry){
    let expiry=cj_int(entry,"expires_at");
    return !cu_desktop() && expiry>0 && expiry<=cu_n("now_ms")/1000;
}
fn cu_needs_signin(entry,active){
    if cu_desktop(){return 0;}
    let login=cj_get(cu_state,"account_login");
    if active && h_equal(cj_text(login,"status"),"rejected") && !cj_int(login,"can_refresh"){return 1;}
    return cu_login_expired(entry) && !cj_int(entry,"can_refresh");
}
fn cu_link(){return cj_get(cu_state,"desktop_link");}
fn cu_link_active(){return !cu_desktop() && cj_int(cu_link(),"enabled");}
fn cu_desktop_route(){return cu_link_active() && !h_equal(cj_text(cu_link(),"state"),"offline");}
fn cu_using_go(){
    if cu_desktop_route(){return h_equal(cj_text(cu_link(),"provider"),"opencode_go");}
    return cu_n("opencode_active");
}
fn cu_phone_login(){
    if cj_get(cu_state,"phone_login"){return cu_n("phone_login");}
    return cu_n("authenticated");
}
fn cu_phone_needs_login(){
    return !cu_desktop() && !cu_n("opencode_active") && cu_phone_login() && cu_needs_signin(cj_get(cu_state,"account"),1);
}
fn cu_login_blocked(){return !cu_desktop_route() && cu_phone_needs_login();}
fn cu_login_reason(entry){
    if cj_int(entry,"imported"){return "Collie can’t renew this imported login automatically. Sign in again on this phone.";}
    return "Collie can’t renew this login automatically. Sign in again to continue.";
}
fn cu_login_wake(wake){
    if cu_desktop(){
        let left=cu_n("phone_until")-cu_n("now_ms");
        if left>0 && (!wake || left<wake){return left;}
        return wake;
    }
    if !cu_n("now_ms"){return wake;}
    let active_delay=cj_int(cj_get(cu_state,"account"),"expires_at")*1000-cu_n("now_ms");
    if active_delay>0 && (!wake || active_delay<wake){wake=active_delay;}
    if !h_equal(cu_s("page"),"accounts"){return wake;}
    let accounts=cu_a("accounts");let i=0;
    while i<j_count(accounts){
        let delay=cj_int(j_at(accounts,i),"expires_at")*1000-cu_n("now_ms");
        if delay>0 && (!wake || delay<wake){wake=delay;}
        i=i+1;
    }
    return wake;
}
// The desktop host can still route independent projects and workers. A normal
// window presents a single conversation, including inside the workspace.
fn cu_single_chat(){return !cu_desktop() || !cu_n("chat_tabs");}
fn cu_chat_only(){return cu_desktop() && !cu_n("workspace_mode") && (cu_single_chat() || cu_n("multi_chat"));}
fn cu_sidebar(){return cu_desktop() && !cu_chat_only() && cu_n("viewport_width")>=960 && !cu_n("sidebar_collapsed");}
fn cu_sidebar_width(){let n=cu_n("sidebar_width");if n<1{n=252;if cu_single_chat(){n=304;}}let limit=cu_n("viewport_width")-526;if limit>520{limit=520;}if limit<220{limit=220;}if n>limit{n=limit;}if n<220{n=220;}return n;}
fn cu_main_width(){let n=cu_n("viewport_width");if n<1{n=1000;}if cu_sidebar(){n=n-cu_sidebar_width()-6;}return n;}
fn cu_chat_width(){
    let width=cu_n("panel_width");if width<1{width=cu_main_width();}
    if cu_thread_split(){width=width-cu_thread_width()-1;}
    if mini_split(){width=width-mini_panel_width()-1;}
    return width;
}
fn cu_content_width(){
    let width=cu_chat_width();let n=width;
    if cu_single_chat(){
        if width>720{n=width-24;}
        if n>1140{n=1140;}
    }else{n=width-48;if n>820{n=820;}}
    if n<160{n=160;}return n;
}
fn cu_body_size(){
    if !cu_single_chat(){return 16;}
    if !cu_desktop(){return 17;}
    if cu_chat_width()<620{return 18;}
    return 19;
}
fn cu_title_size(){if !cu_desktop() || cu_chat_width()<465{return 21;}return 25;}
fn cu_picture_size(){if cu_desktop() && cu_single_chat() && cu_chat_width()>=540{return 38;}return 31;}
fn cu_gutter(){if cu_desktop() && cu_single_chat() && cu_chat_width()>=720{return 24;}return 16;}
fn cu_welcome_width(){let n=cu_content_width()-36;if n>480{n=480;}return n;}
fn cu_dialog_width(){let n=cu_main_width()-32;if n>560{n=560;}if n<240{n=240;}return n;}
fn cu_overlay_bg(){if cu_desktop(){return "#00000000";}return "#99000000";}
fn cu_session_loading(){return h_len(cu_s("pending_session_id"))>0;}
fn cu_selected_session(){if cu_session_loading(){return cu_s("pending_session_id");}return cu_s("session_id");}
fn cu_project_name(){if cu_single_chat() && !h_len(cu_s("project_id")){return "Personal";}let name=cu_s("project_name");if h_len(name){return name;}return "Personal chats";}
fn cu_project_bg(id){if h_equal(id,cu_s("project_id")){return "#28382d";}return "#232c33";}
fn cu_project_list_height(){let n=j_count(cu_a("projects"))*100;let cap=cu_n("viewport_height")-390;if cap<96{cap=96;}if cap>360{cap=360;}if n>cap{n=cap;}return n;}
fn cu_chat_title(){let rows=cu_a("sessions");let i=0;while i<j_count(rows){let row=j_at(rows,i);if h_equal(cj_text(row,"id"),cu_selected_session()){return cu_clip(cj_text(row,"title"),70);}i=i+1;}return "New conversation";}
fn cu_array(o,key){let value=cj_get(o,key);if !value || j_kind(value)!=3{return j_array();}return value;}
fn cu_a(key){return cu_array(cu_state,key);}
fn cu_set(key,text){j_set(cu_state,key,j_string(text));return 0;}
fn cu_int(key,n){j_set(cu_state,key,j_int(n));return 0;}
fn cu_copy(o){let n=j_object();if o && j_kind(o)==4{let fields=j_value(o);let i=0;while i<h_count(fields){let pair=h_at(fields,i);j_set(n,load64(pair),load64(pair+8));i=i+1;}}return n;}
fn cu_merge(o,patch){if patch && j_kind(patch)==4{let fields=j_value(patch);let i=0;while i<h_count(fields){let pair=h_at(fields,i);j_set(o,load64(pair),load64(pair+8));i=i+1;}}return o;}
fn cu_k(prefix,id){return cu_key(prefix,m_int(id));}
fn cu_clip(text,limit){let n=h_len(text);if n<=limit{return text;}n=limit;while n>0 && (load8(text+n)&192)==128{n=n-1;}return m_cat(h_slice(text,n),"…");}
fn cu_lower(text){let n=h_len(text);let p=m_take(n+1);let i=0;while i<n{let c=load8(text+i);if c>=65 && c<=90{c=c+32;}store8(p+i,c);i=i+1;}return p;}
fn cu_has(text,query){return h_find(cu_lower(text),cu_lower(query))>=0;}
fn cu_items(array){let list=ui_items();let i=0;while i<j_count(array){ui_item_add(list,j_at(array,i));i=i+1;}return list;}
fn cu_indices(array,start,limit){let list=ui_items();let i=start;while i<j_count(array) && i<start+limit{ui_item_add(list,i);i=i+1;}return list;}
fn cu_expanded(key){let object=cj_get(cu_state,"expanded");if !object || j_kind(object)!=4{return 0;}return cj_int(object,key);}
fn cu_toggle(key){let object=cu_copy(cj_get(cu_state,"expanded"));j_set(object,key,j_bool(!cu_expanded(key)));j_set(cu_state,"expanded",object);return 0;}
fn cu_text_runs(text){return rt_cached_markdown_tables(text);}
fn cu_code_runs(text){return rt_code(text,"#c5e3ae","#e6c3a6","#c9b5e8","#8e9d9f");}
fn cu_line_count(text){let n=h_len(text);let count=1;let i=0;while i<n{if load8(text+i)==10{count=count+1;}i=i+1;}return count;}
fn cu_line_numbers(text){let b=m_buffer();let count=cu_line_count(text);let i=1;while i<=count{if i>1{m_text(b,"\n");}m_text(b,m_int(i));i=i+1;}return m_data(b);}
fn cu_line_label(text){let count=cu_line_count(text);let suffix=" lines";if count==1{suffix=" line";}return m_cat(m_int(count),suffix);}
fn cu_fold_label(title,expanded){if !expanded{return title;}if h_equal(title,"Show program"){return "Hide program";}if h_starts(title,"▸ "){return m_cat("▾ ",title+4);}return title;}
fn cu_copy_label(code){if code{return "Copy program";}return "Copy result";}
fn cu_register(list,value){ui_item_add(list,value);return load64(list);}
fn cu_preview(view){return cu_register(cu_previews,view);}
fn cu_copy_text(text){return cu_register(cu_copies,text);}
fn cu_audio_id(state){
    if !h_equal(cj_text(state,"page"),"preview"){return "";}
    let file=cj_get(state,"preview");if h_equal(cj_text(file,"type"),"video"){file=cj_get(file,"audio");}
    return cj_text(file,"audio_id");
}
fn cu_sound_action(){if cu_n("sample_playing"){return "Stop audio";}return "Play audio";}
fn cu_media_time(ms){
    let seconds=ms/1000;let label=m_cat(m_int(seconds/60),":");
    if seconds%60<10{label=m_cat(label,"0");}
    label=m_cat(label,m_int(seconds%60));
    if ms%1000{label=m_cat(label,m_cat(".",m_int(ms%1000/100)));}
    return label;
}
fn cu_sample_height(){
    if !h_equal(cu_s("page"),"preview"){return 70;}
    let n=(cu_n("viewport_width")-72)*3/16;
    if n<64{return 64;}if n>224{return 224;}return n;
}
fn cu_media_frame_file(file,index){
    let part=cu_copy(j_at(cu_array(file,"frames"),index));
    j_set(part,"path",j_string(m_cat(cj_text(file,"path"),m_cat(" · ",cu_media_time(cj_int(part,"at_ms"))))));
    return part;
}
fn cu_clip_range(file){
    let start=cj_int(file,"start_ms");let duration=cj_int(file,"duration_ms");
    return m_cat(cu_media_time(start),m_cat(" – ",cu_media_time(start+duration)));
}
fn cu_media_summary(file){
    if h_equal(cj_text(file,"type"),"audio"){return m_cat("Audio · ",cu_clip_range(file));}
    let n=j_count(cu_array(file,"frames"));let label=m_cat(m_int(n)," frames");
    if n==1{label="1 frame";}
    if cj_get(file,"audio"){return m_cat(label,m_cat(" · Audio ",cu_clip_range(cj_get(file,"audio"))));}
    return m_cat(label," · No audio");
}
fn cu_file_title(file){
    let name=cj_text(file,"name");if h_len(name){return name;}return cj_text(file,"path");
}
fn cu_file_caption(file){
    let kind=cj_text(file,"type");let size=cu_size(cj_int(file,"file_bytes"));
    if h_equal(kind,"audio"){return m_cat("Audio · ",size);}
    if h_equal(kind,"video"){return m_cat("Video · ",size);}
    return size;
}
fn cu_preview_caption(file){
    if cj_get(file,"at_ms"){return m_cat("Video frame",cu_preview_hint());}
    return m_cat(m_cat(m_int(cj_int(file,"width")),m_cat(" × ",m_int(cj_int(file,"height")))),cu_preview_hint());
}
fn cu_size(n){if n>=1048576{return m_cat(m_int((n+524288)/1048576)," MB");}if n<1024{return m_cat(m_int(n)," B");}return m_cat(m_int((n+512)/1024)," KB");}
fn cu_short(n){if n<1000{return m_int(n);}if n<10000{return m_cat(m_cat(m_int(n/1000),m_cat(".",m_int(n/100%10))),"k");}return m_cat(m_int((n+500)/1000),"k");}
fn cu_context(){if cu_n("context_unavailable"){return "Context unavailable";}return m_cat(m_cat(m_cat(m_cat("Context ",cu_context_estimate()),cu_short(cu_n("used"))),m_cat(" / ",cu_short(cu_n("total")))),"");}
fn cu_status(){if cu_n("script_paused") && !cu_n("busy"){if h_len(cu_s("script_reason")){return cu_s("script_reason");}return "Script paused";}let s=cu_s("status");if h_len(s){return s;}if cu_n("busy"){return "Working…";}return "Ready";}
fn cu_active(){let rows=cu_a("workers");let i=0;let n=0;while i<j_count(rows){let value=j_at(j_at(rows,i),1);if !cu_terminal(j_value(j_at(value,2))){n=n+1;}i=i+1;}return n;}
fn cu_terminal(status){return h_equal(status,"done") || h_equal(status,"failed") || h_equal(status,"cancelled") || h_equal(status,"paused");}
fn cu_worker(){let rows=cu_a("workers");let i=0;while i<j_count(rows){let row=j_at(rows,i);if j_value(j_at(row,0))==cu_n("worker"){return j_at(row,1);}i=i+1;}return 0;}
fn cu_worker_rows(){let rows=cu_a("workers");let out=ui_items();let phase=0;while phase<2{let i=j_count(rows);while i>0{i=i-1;let row=j_at(rows,i);let v=j_at(row,1);let status=j_value(j_at(v,2));let first=!cu_terminal(status) || h_equal(status,"paused");if first==(phase==0){ui_item_add(out,row);}}phase=phase+1;}return out;}
fn cu_worker_preview(v){
    let text=j_value(j_at(v,4));
    if !h_len(text) && !(j_count(v)>6 && h_starts(j_value(j_at(v,6)),"@delegate/")){text=j_value(j_at(v,3));}
    if !h_len(text){text=j_value(j_at(v,1));}
    return cu_clip(text,180);
}
fn cu_filter_sessions(){
    let rows=cu_a("sessions");let out=ui_items();let query=h_trim(cu_s("query"));let skip=cu_n("session_offset");let matches=0;let all=0;let i=0;
    while i<j_count(rows){let row=j_at(rows,i);if !cu_desktop() || h_equal(cj_text(row,"project_id"),cu_s("project_id")){all=all+1;if !h_len(query) || cu_has(m_cat(cj_text(row,"title"),cj_text(row,"preview")),query){if matches>=skip && load64(out)<50{ui_item_add(out,row);}matches=matches+1;}}i=i+1;}
    cu_entries_all=all;cu_entries_matches=matches;return out;
}
fn cu_session_count(){if cu_n("sessions_loading"){return "Loading conversations…";}if h_len(h_trim(cu_s("query"))){return m_cat(m_cat(m_int(cu_entries_matches),m_cat(" of ",m_int(cu_entries_all)))," conversations");}let suffix=" conversations";if cu_entries_all==1{suffix=" conversation";}return m_cat(m_int(cu_entries_all),suffix);}
fn cu_observation(card){let o=cj_get(card,"observation");if !o || j_kind(o)!=4{return 0;}return o;}
fn cu_result_state(o){let state=cj_text(o,"state");if h_equal(state,"rejected"){return "Rejected";}if h_equal(state,"error"){return "Error";}if h_equal(state,"waiting"){return "Waiting";}if cj_int(o,"exit_code")==0{return "Completed";}return m_cat("Exit ",uv_number(cj_int(o,"exit_code")));}
fn cu_can_stop(){return cu_n("busy") && cu_stream_here(cu_thread());}
fn cu_can_steer(){return cu_can_stop() && h_len(cu_s("steer_id")) && !j_count(cu_a("attachments"));}
fn cu_stop_only(){return cu_can_stop() && !cu_can_steer();}
fn cu_send_enabled(){if cu_n("busy") && !cu_can_steer(){return cu_can_stop();}return h_len(h_trim(cu_s("draft"))) || j_count(cu_a("attachments"));}
fn cu_send_label(){if cu_can_steer(){return "Steer reply";}if cu_can_stop(){return "Stop response";}return "Send message";}
fn cu_send_icon(){if cu_stop_only(){return "■";}return "↑";}
fn cu_send_color(){if cu_can_stop(){return "#f1aaa6";}return "#c5e3ae";}


fn cu_session_bg(entry){if cj_int(entry,"current"){return "#202c25";}return "#191f25";}
fn cu_role_title(role){if h_equal(role,"user"){return "Task from Collie";}return "Assistant";}
fn cu_view_label(file,mode){let image=h_equal(cj_text(file,"type"),"image");if mode==0{if image{return "Open image: ";}return "Open file: ";}if mode==1{if image{return "Image · ";}return "File · ";}if image{return "Open image";}return "Open file";}
fn cu_worker_title(){let selected=cu_worker();if selected{return j_value(j_at(selected,0));}return "Workers";}
fn cu_worker_subtitle(){let selected=cu_worker();if selected{return m_cat(m_cat("Worker #",m_int(cu_n("worker"))),m_cat(" · ",j_value(j_at(selected,2))));}return m_cat(m_cat(m_int(cu_active())," active · "),m_cat(m_int(j_count(cu_a("workers")))," total · tap a worker to view messages"));}

fn cu_context_estimate(){if cu_n("estimated"){return "~";}return "";}
fn cu_progress(){let total=cu_n("total");if total<1{return 0;}let value=cu_n("used")*1000/total;if value>1000{value=1000;}return value;}

fn cu_model_network_bg(mode){let current=cu_s("model_network");if !h_len(current){current="default";}if h_equal(current,mode){return "#354b3a";}return "#242d34";}

fn cu_preview_hint(){if cu_desktop(){return " · Scroll to zoom, drag to pan";}return " · Pinch to zoom";}
