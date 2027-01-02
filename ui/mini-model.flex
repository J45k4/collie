// Shared, local tools. Android keeps modified app sources in the isolated
// mini-app VM. Only unmodified built-ins use these native chat surfaces.
import "model.flex";
import "clock-text.flex";
import "terminal.flex";
import "app-window.flex";
fn mini_browser(){return !cu_desktop() && cu_n("browser_ready");}
fn mini_known(id){return (mini_browser() && h_equal(id,"browser")) || (h_len(cu_s("phone_serial")) && h_equal(id,"android")) || (cu_n("box_available") && h_equal(id,"container")) || (cu_n("streams_ready") && h_equal(id,"streams")) || (cu_desktop() && (h_equal(id,"clock") || h_equal(id,"terminal"))) || h_equal(id,"pomodoro") || h_equal(id,"notes") || h_equal(id,"tally");}
fn mini_base_catalog(){
    if cu_desktop(){
        return j_parse("[{\"id\":\"clock\",\"title\":\"Alarms & Timers\",\"subtitle\":\"Alerts on this computer\",\"builtin\":true,\"stock\":true},{\"id\":\"pomodoro\",\"title\":\"Focus Timer\",\"subtitle\":\"25 min focus · 5 min break\",\"builtin\":true,\"stock\":true},{\"id\":\"notes\",\"title\":\"Quick Notes\",\"subtitle\":\"Write down ideas\",\"builtin\":true,\"stock\":true},{\"id\":\"tally\",\"title\":\"Tally Counters\",\"subtitle\":\"Count tasks, reps or habits\",\"builtin\":true,\"stock\":true}]");
    }
    return cu_a("apps");
}
fn mini_catalog(){
    let apps=mini_base_catalog();if !cu_desktop() && !cu_n("streams_ready") && !mini_browser(){return apps;}
    let all=j_array();let i=0;
    if mini_browser(){j_push(all,j_parse("{\"id\":\"browser\",\"title\":\"Browser\",\"subtitle\":\"Browse here · Saved Collie profile\",\"builtin\":true,\"stock\":true}"));}
    if cu_desktop() && h_len(cu_s("phone_serial")){j_push(all,j_parse("{\"id\":\"android\",\"title\":\"Android\",\"subtitle\":\"Control one app or the whole device\",\"builtin\":true,\"stock\":true}"));}
    if cu_n("box_available"){j_push(all,j_parse("{\"id\":\"container\",\"title\":\"Container desktop\",\"subtitle\":\"Control Firefox in isolated Linux\",\"builtin\":true,\"stock\":true}"));}
    if cu_desktop(){j_push(all,j_parse("{\"id\":\"terminal\",\"title\":\"Terminal\",\"subtitle\":\"Local shell in your project · Ctrl+J\",\"builtin\":true,\"stock\":true}"));}
    if cu_n("streams_ready"){j_push(all,j_parse("{\"id\":\"streams\",\"title\":\"Streams\",\"subtitle\":\"Live screens, cameras and audio\",\"builtin\":true,\"stock\":true}"));}
    while i<j_count(apps){let row=j_at(apps,i);let id=cj_text(row,"id");if !h_equal(id,"streams") && !(mini_browser() && h_equal(id,"browser")){j_push(all,row);}i=i+1;}
    return all;
}
fn mini_entry(id){
    let apps=mini_catalog();let i=0;
    while i<j_count(apps){let row=j_at(apps,i);if h_equal(cj_text(row,"id"),id){return row;}i=i+1;}
    return 0;
}
fn mini_stock(id){
    if !mini_known(id){return 0;}
    return cu_desktop() || cj_int(mini_entry(id),"stock");
}
fn mini_in_chat(){return !term_open() && (aw_native() || mini_known(cu_s("mini_open"))) && cu_single_chat() && !cu_thread_open();}
fn mini_open(){return term_open() || mini_in_chat();}
fn mini_wide_width(width){
    let n=width*59/100;if n>width-353{n=width-353;}if n>992{n=992;}return n;
}
fn mini_split(){return cu_desktop() && !aw_attached() && mini_in_chat() && cu_n("panel_width")>=710;}
fn mini_panel_width(){
    if aw_inline(){return aw_inline_width();}
    if aw_float(){return aw_width();}
    if aw_full(){return aw_space();}
    let width=cu_n("panel_width");let n=cu_thread_width();
    if width>=710{
        if h_equal(cu_s("mini_open"),"streams") || h_equal(cu_s("mini_open"),"container"){
            // Leave room for chat while keeping small desktop text legible.
            n=mini_wide_width(width);
        }else{n=width*41/100;if n<356{n=356;}if n>620{n=620;}}
    }
    return n;
}
fn mini_icon_source(id){
    if h_equal(id,"clock"){return "resource:drawable/collie_alarm";}
    if h_equal(id,"pomodoro"){return "resource:drawable/collie_timer";}
    return m_cat("resource:drawable/collie_",id);
}
fn mini_save(id,state){
    let command=cu_command("save_mini");j_set(command,"id",j_string(id));j_set(command,"state",state);return command;
}
fn mini_launch(id){
    if !mini_entry(id){return c_error("This app is no longer available.");}
    if aw_native(){cu_set("page","chat");cu_notice("Close the current app before opening another.");return cu_command("none");}
    aw_forget();cu_set("page","chat");cu_set("apps_query","");
    if mini_browser() && h_equal(id,"browser"){return cu_command("open_browser");}
    if !mini_stock(id){
        let command=cu_command("launch_app");j_set(command,"id",j_string(id));return command;
    }
    if cu_thread_open(){
        let next=cu_thread_switch(0);if cu_thread_open(){return next;}
    }
    if cu_desktop() && h_equal(id,"terminal"){return term_launch();}
    if h_equal(id,"container") || h_equal(id,"android"){cu_box_reset();cu_set("mini_open",id);return cu_command("hide_keyboard");}
    if h_equal(id,"streams"){cu_media_reset();cu_set("mini_open",id);return cu_command("hide_keyboard");}
    if h_equal(id,"pomodoro") || h_equal(id,"clock"){
        cu_set("mini_open",id);return cu_command("hide_keyboard");
    }
    let command=cu_command("load_mini");j_set(command,"id",j_string(id));return command;
}
// A host launch request has no UI event or arbitrary command payload. Resolve
// the ID against this window's current menu, using the normal Apps paths.
fn mini_from_chat(request,out){
    let id=cj_text(request,"app_id");let browser=cu_desktop() && h_equal(id,"browser");
    if browser{id="container";}
    let none=cu_command("none");
    if aw_native() || !cu_single_chat() || !h_equal(cu_s("page"),"chat") || cu_session_loading() || cu_thread_open() ||
        cu_n("workspace_close") || cu_n("workspace_menu") || cu_n("workspace_drawer") ||
        cj_int(cj_get(cu_state,"permission_request"),"request_id") || cj_int(cj_get(cu_state,"admin_request"),"id"){return none;}
    if cu_desktop() && (!h_len(cu_s("session_id")) || !h_equal(cj_text(request,"chat_session"),cu_s("session_id"))){return none;}
    if cu_desktop() && h_starts(id,"linux:"){
        j_set(out,"launch_ok",j_bool(1));return none;
    }
    if cu_n("box_starting") || cu_n("box_forget") || cu_n("media_forget"){return none;}
    let same=h_equal(cu_s("mini_open"),id);
    if !same && (cu_n("box_running") || cu_n("media_video") || cu_n("media_audio")){return none;}
    if browser && cu_n("box_manual") && (!cj_int(request,"browser_slot") || cj_int(request,"browser_slot")==cu_n("box_slot")){return none;}
    if !cu_desktop() && h_equal(id,"clock") && cu_n("clock_ready"){
        if mini_open(){mini_close();}
        j_set(out,"launch_ok",j_bool(1));return cu_command("new_alarm_draft");
    }
    if !mini_entry(id){return none;}
    if same && (!browser || cu_n("box_running")){
        j_set(out,"launch_ok",j_bool(1));return none;
    }
    if mini_open(){mini_close();}
    let command=mini_launch(id);
    if browser{
        cu_int("box_starting",1);command=cu_command("box_arm");
    }else if term_open(){
        // A chat reply must not redirect the user's next keystrokes to a shell.
        j_set(command,"from_chat",j_bool(1));j_set(command,"focus_key",j_string(""));
    }else if h_equal(cj_text(command,"kind"),"load_mini") && cu_desktop(){
        // The window receives saved notes and counters, never the VM.
        let saved=cj_get(request,"mini_data");if !saved || j_kind(saved)!=4{return none;}
        cu_set("mini_open",id);j_set(cu_state,"mini_data",saved);command=cu_command("hide_keyboard");
    }
    if cj_get(command,"error") || (term_open() && h_len(cu_s("terminal_error"))){return none;}
    j_set(out,"launch_ok",j_bool(1));return command;
}
fn mini_close(){
    aw_forget();
    if term_open(){return term_hide();}
    if h_equal(cu_s("mini_open"),"container") || h_equal(cu_s("mini_open"),"android"){cu_box_reset();}
    if h_equal(cu_s("mini_open"),"streams"){cu_media_reset();}
    cu_set("mini_open","");j_set(cu_state,"mini_data",j_object());return cu_command("hide_keyboard");
}
fn mini_compose(text){
    if h_len(h_trim(cu_s("draft"))){cu_notice("Your message is still here. Send or clear it first.");return cu_command("none");}
    mini_close();cu_set("page","chat");cu_set("draft",text);
    let command=cu_command("focus");j_set(command,"key",j_string(cu_input_key()));return command;
}
// Only an active, visible timer needs a wake-up. Advance from wall time on
// return from sleep instead of saving state and counting ticks every second.
fn mini_timer(){return cj_get(cu_state,"focus_timer");}
fn mini_running(){return cj_int(mini_timer(),"running");}
fn mini_duration(timer){
    if cj_int(timer,"break_mode"){return 300;}
    let n=cj_int(timer,"minutes");if n<1 || n>99{n=25;}return n*60;
}
fn mini_left(){
    let timer=mini_timer();if !cj_int(timer,"initialized"){return mini_duration(timer);}
    let n=cj_int(timer,"remaining");if n<0{return 0;}if n>mini_duration(timer){return mini_duration(timer);}return n;
}
fn mini_pad(n){if n<10{return m_cat("0",m_int(n));}return m_int(n);}
fn mini_time(){let n=mini_left();return m_cat(mini_pad(n/60),m_cat(":",mini_pad(n%60)));}
fn mini_progress(){let total=mini_duration(mini_timer());return (total-mini_left())*1000/total;}
fn mini_timer_visible(){
    if aw_attached() && h_equal(cu_s("mini_open"),"pomodoro") && !aw_timer_card(){return 0;}
    return cu_single_chat() && !cu_thread_open() && !cu_session_loading() && cj_int(mini_timer(),"pinned") && mini_stock("pomodoro");
}
fn mini_focus_wake(){
    if !mini_running() || !cu_single_chat(){return 0;}
    let active=h_equal(cu_s("page"),"apps") || (h_equal(cu_s("page"),"chat") && (mini_timer_visible() || h_equal(cu_s("mini_open"),"pomodoro")));
    if !active{return 0;}
    let delta=cj_int(mini_timer(),"end_ms")-cu_n("now_ms");
    if delta<=0{return 0;}return (delta-1)%1000+1;
}
fn mini_wake(){
    let wake=mini_focus_wake();
    if cu_desktop() && cu_single_chat() && h_equal(cu_s("page"),"chat"){
        let rows=cu_a("clocks");let i=0;
        while i<j_count(rows){
            let clock=j_at(rows,i);let delta=cj_int(clock,"due")-cu_n("now_ms");
            if delta>0 && cj_int(clock,"seconds") && !cj_int(clock,"fired") && (h_equal(cu_s("mini_open"),"clock") || (!i && !cu_n("clock_hidden") && !cu_thread_open())){
                let delay=(delta-1)%1000+1;if !wake || delay<wake{wake=delay;}
            }
            i=i+1;
        }
    }
    return wake;
}
fn mini_sync(){
    if !mini_running() || !cu_n("now_ms"){return 0;}
    let timer=cu_copy(mini_timer());let deadline=cj_int(timer,"end_ms");let now=cu_n("now_ms");
    // Earlier Android counters used remaining seconds without a deadline.
    if !deadline{
        deadline=now+mini_left()*1000;j_set(timer,"end_ms",j_int(deadline));j_set(timer,"pinned",j_int(1));
    }
    let remaining=0;if deadline>now{remaining=(deadline-now+999)/1000;}
    if remaining>mini_duration(timer){remaining=mini_duration(timer);}
    j_set(timer,"remaining",j_int(remaining));
    if !remaining{
        j_set(timer,"running",j_int(0));j_set(timer,"_tick_ms",j_int(0));j_set(timer,"end_ms",j_int(0));
        if !cj_int(timer,"break_mode"){j_set(timer,"sessions",j_int(cj_int(timer,"sessions")+1));}
    }
    j_set(cu_state,"focus_timer",timer);return 0;
}
fn mini_timer_action(action,minutes){
    if !mini_stock("pomodoro"){return cu_command("none");}
    let timer=cu_copy(mini_timer());let left=mini_left();let running=mini_running();
    if !minutes && ((h_equal(action,"mini_focus") && !cj_int(timer,"break_mode")) || (h_equal(action,"mini_break") && cj_int(timer,"break_mode"))){return cu_command("none");}
    if !minutes && h_equal(action,"mini_toggle"){
        running=!running;if !left{left=mini_duration(timer);}
    }else if h_equal(action,"mini_pin"){
        j_set(timer,"pinned",j_int(!cj_int(timer,"pinned")));
    }else{
        if h_equal(action,"mini_break"){j_set(timer,"break_mode",j_int(1));}
        if h_equal(action,"mini_focus") || minutes{j_set(timer,"break_mode",j_int(0));}
        if minutes{j_set(timer,"minutes",j_int(minutes));}
        left=mini_duration(timer);running=minutes>0;
    }
    if running && !h_equal(action,"mini_pin"){j_set(timer,"pinned",j_int(1));}
    j_set(timer,"running",j_int(running));j_set(timer,"remaining",j_int(left));j_set(timer,"initialized",j_int(1));
    let end=0;
    if running{
        end=cu_n("now_ms")+left*1000;
        if h_equal(action,"mini_pin"){end=cj_int(timer,"end_ms");}
    }
    j_set(timer,"end_ms",j_int(end));j_set(timer,"_tick_ms",j_int(running*1000));
    j_set(cu_state,"focus_timer",timer);
    return mini_save("pomodoro",timer);
}
fn mini_focus_request(text){
    // A focus session is distinct from an alarm in the system Clock.
    if h_len(text)>96{return 0;}
    let t=cu_lower(text);let n=h_len(t);
    if n && load8(t+n-1)==46{t=h_slice(t,n-1);}
    if h_equal(t,"/focus") || h_equal(t,"start a focus session") || h_equal(t,"start focus timer"){return 25;}
    let shortcut=h_starts(t,"/focus ");
    if shortcut{t=t+7;}else if h_starts(t,"start a "){t=t+8;}else{return 0;}
    let minutes=0;let at=0;
    while at<2 && load8(t+at)>=48 && load8(t+at)<=57{minutes=minutes*10+load8(t+at)-48;at=at+1;}
    let tail=t+at;if shortcut && !h_len(tail){return minutes;}
    if h_equal(tail,"-minute focus session") || h_equal(tail," minute focus session") || h_equal(tail,"-minute focus timer") || h_equal(tail," minute focus timer"){return minutes;}
    return 0;
}
fn mini_note_text(item){if item && j_kind(item)==2{return j_value(item);}return "Unreadable note";}
fn mini_values(data,notes){
    if notes{return cu_array(data,"notes");}
    if !cj_get(data,"items"){return j_parse("[{\"name\":\"Water glasses\",\"count\":0},{\"name\":\"Tasks done\",\"count\":0}]");}
    return cu_array(data,"items");
}
fn mini_items_event(action,id,type,value){
    let current=cu_s("mini_open");
    let notes=h_equal(current,"notes");if !notes && !h_equal(current,"tally"){return cu_command("none");}
    let data=cu_copy(cj_get(cu_state,"mini_data"));let rows=mini_values(data,notes);let n=j_count(rows);
    if h_equal(action,"mini_summarize") && notes{
        let text=m_buffer();m_text(text,"Summarize and organize my Quick Notes:\n");
        let i=0;while i<n{m_text(text,"- ");m_text(text,mini_note_text(j_at(rows,i)));m_text(text,"\n");i=i+1;}
        return mini_compose(m_data(text));
    }
    if h_equal(action,"mini_draft"){
        if !value || j_kind(value)!=2{return c_error("Enter text.");}
        j_set(data,"draft",j_string(cu_clip(j_value(value),4096)));
        if h_equal(type,"submit"){action="mini_add";}
    }
    let next=j_array();let addition=0;
    if h_equal(action,"mini_add"){
        let draft=h_trim(cj_text(data,"draft"));
        if !h_len(draft){return cu_command("none");}
        if n>=200{cu_notice("Remove an item before adding another.");return cu_command("none");}
        if notes{j_push(next,j_string(draft));}else{
            addition=j_object();j_set(addition,"name",j_string(cu_clip(draft,120)));j_set(addition,"count",j_int(0));
        }
        j_set(data,"draft",j_string(""));
    }
    let i=0;while i<n{
        let item=j_at(rows,i);
        if i==id && !notes && (h_equal(action,"mini_plus") || h_equal(action,"mini_minus") || h_equal(action,"mini_zero")){
            let count=cj_int(item,"count");
            if h_equal(action,"mini_minus"){count=count-1;}else if h_equal(action,"mini_plus"){count=count+1;}else{count=0;}
            item=cu_copy(item);j_set(item,"count",j_int(count));
        }
        if i!=id || !h_equal(action,"mini_remove"){j_push(next,item);}
        i=i+1;
    }
    if addition{j_push(next,addition);}
    if notes{j_set(data,"notes",next);}else{j_set(data,"items",next);}
    if h_len(j_dump(data))>262144{cu_notice("This mini-app has reached its storage limit.");return cu_command("none");}
    j_set(cu_state,"mini_data",data);let command=mini_save(current,data);
    if h_equal(action,"mini_draft"){j_set(command,"editing",j_bool(1));}
    return command;
}
fn mini_event(action,id,type,value){
    if h_equal(action,"mini_close"){return mini_close();}
    if h_equal(action,"mini_expand"){return mini_launch("pomodoro");}
    if h_equal(action,"mini_inline"){mini_close();return cu_command("none");}
    if h_equal(action,"mini_edit"){return mini_compose(m_cat("Edit my mini-app '",m_cat(cu_s("mini_open"),"': ")));}
    if h_equal(action,"mini_toggle") || h_equal(action,"mini_pin") || h_equal(action,"mini_focus") || h_equal(action,"mini_reset") || h_equal(action,"mini_break"){
        return mini_timer_action(action,0);
    }
    return mini_items_event(action,id,type,value);
}
