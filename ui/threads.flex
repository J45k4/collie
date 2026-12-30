// The visible timeline is a projection. Never renumber the persisted transcript
// when switching lanes or paging past tool activity.
import "../lib/threads.flex";
import "model.flex";
fn cu_thread(){return cu_n("thread_id");}
fn cu_parent(){return thread_parent(cu_a("cards"),cu_thread());}
fn cu_thread_open(){return cu_thread() && cu_parent();}
fn cu_thread_width(){
    let width=cu_n("panel_width");if !width{width=cu_main_width();}
    if width<710{return width;}
    let n=width*39/100;if n<336{n=336;}if n>540{n=540;}return n;
}
fn cu_thread_split(){return cu_desktop() && cu_thread_open() && cu_n("panel_width")>=710;}
fn cu_composer_key(key){if cu_thread_open(){return m_cat("thread-",key);}return key;}
fn cu_lane_cards(id){
    let cards=cu_a("cards");let lane=j_array();let roots=h_vec();let i=0;
    while i<j_count(cards){
        let card=j_at(cards,i);let parent=cj_int(card,"thread_id");let row=0;
        if parent==id{
            row=cu_copy(card);j_set(row,"display_key",j_string(cu_k("card-",i)));
            if i<cu_n("login_restored_through") && (cu_desktop() || (cu_n("authenticated") && !cu_login_blocked())) && h_equal(cj_text(card,"kind"),"error"){
                j_set(row,"login_restored",j_bool(1));
                if login_retryable(cu_state,i+1){j_set(row,"retry_id",j_int(i+1));}
            }
            if !id && thread_message(card){j_set(row,"root_id",j_int(i+1));}
            j_push(lane,row);
        }
        // Earlier positions point to projected rows, never the saved cards.
        // Count replies in this pass even when the parent is on an older page.
        if !id{
            if parent>0 && parent<=i && thread_message(card){
                let root=h_at(roots,parent-1);
                if root{j_set(root,"reply_count",j_int(cj_int(root,"reply_count")+1));}
            }
            h_add(roots,row);
        }
        i=i+1;
    }
    if j_count(lane){j_set(j_at(lane,j_count(lane)-1),"latest",j_bool(1));}
    return lane;
}
fn cu_lane_begin(cards,offset){
    let start=j_count(cards)-40-offset;if start<0{start=0;}
    // Label just this page of the derived main timeline. Older unstamped
    // messages have no reliable date, even if the session changed today.
    let previous="";let i=start;
    while i<j_count(cards) && i<start+40{
        let row=j_at(cards,i);let stamp=cj_text(row,"local_stamp");
        if cj_int(row,"root_id") && h_len(stamp)==16{
            let day=h_slice(stamp,10);
            if !h_equal(day,previous){
                previous=day;if h_equal(day,cu_s("local_day")){day="Today";}
                j_set(row,"day_label",j_string(day));
            }
        }
        i=i+1;
    }
    return start;
}
fn cu_thread_count(replies){
    let i=0;let count=0;
    while i<j_count(replies){if thread_message(j_at(replies,i)){count=count+1;}i=i+1;}
    return count;
}
fn cu_thread_label(count){
    if !count{return "Reply in thread";}
    if count==1{return "1 reply";}
    return m_cat(m_int(count)," replies");
}
fn cu_thread_color(id,count){if id==cu_thread() || count{return "#c5e3ae";}return "#94a7ab";}
fn cu_thread_bg(id){if id==cu_thread(){return "#2c4035";}return "#192329";}
fn cu_parent_author(){if h_equal(cj_text(cu_parent(),"kind"),"user"){return "You";}return "Collie";}
fn cu_thread_switch(id){
    if id && !thread_parent(cu_a("cards"),id){return c_error("This message is no longer available.");}
    if id!=cu_thread(){
        if j_count(cu_a("attachments")){cu_notice("Send or remove your attachments before switching threads.");return cu_command("none");}
        let drafts=cu_copy(cj_get(cu_state,"thread_drafts"));
        j_set(drafts,m_int(cu_thread()),j_string(cu_s("draft")));
        cu_set("draft",cj_text(drafts,m_int(id)));j_set(drafts,m_int(id),j_string(""));
        j_set(cu_state,"thread_drafts",drafts);cu_int("thread_id",id);cu_int("thread_offset",0);
    }
    cu_set("page","chat");let command=cu_command("focus");j_set(command,"key",j_string(cu_input_key()));return command;
}
fn cu_input_key(){if cu_thread_open(){return "thread-draft";}return "composer-draft";}
fn cu_input_hint(){if cu_can_steer(){return "Steer Collie…";}if cu_thread_open(){return "Reply in thread…";}return "Message Collie…";}
fn cu_input_label(){if cu_thread_open(){return "Reply in thread";}return "Message Collie";}
fn cu_stream_here(id){return cu_n("reply_thread")==id;}
fn cu_other_reply(){
    return (cu_n("busy") || cu_n("continuation")) && !cu_stream_here(cu_thread());
}
fn cu_other_reply_label(){
    if cu_n("reply_thread"){
        if cu_n("busy"){return "Replying in a thread  ›";}
        return "Saved program in a thread  ›";
    }
    if cu_n("busy"){return "Replying in main chat  ›";}
    return "Saved program in main chat  ›";
}
fn cu_lane_live(id){if cu_stream_here(id){return cu_chat_live();}return j_object();}
fn cu_lane_page(id,older){
    let key="card_offset";if id{key="thread_offset";}
    let n=cu_n(key)-40;
    if older{n=cu_n(key)+40;let max=j_count(cu_lane_cards(id))-40;if n>max{n=max;}}
    if n<0{n=0;}cu_int(key,n);return cu_command("none");
}
fn cu_has_threads(){
    let cards=cu_a("cards");let i=j_count(cards);
    while i>0{i=i-1;if cj_int(j_at(cards,i),"thread_id"){return 1;}}
    return 0;
}
fn cu_thread_index(){
    let cards=cu_a("cards");let rows=j_array();let seen=j_object();let i=j_count(cards);
    while i>0{
        i=i-1;let reply=j_at(cards,i);let id=cj_int(reply,"thread_id");
        if id && thread_message(reply) && thread_parent(cards,id){
            let key=m_int(id);let latest=cj_get(seen,key);
            if !latest{latest=cu_copy(reply);j_set(seen,key,latest);j_push(rows,latest);}
            j_set(latest,"reply_count",j_int(cj_int(latest,"reply_count")+1));
        }
    }
    return rows;
}
fn cu_thread_preview(card){
    let text=h_trim(cj_text(card,"text"));if !h_len(text){return "Attachment";}
    return cu_clip(rt_plain(text),180);
}
