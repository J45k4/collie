// Placement is transient UI state. Only the live panel moves. No extra
// transcript record, app launch, session token or saved media is involved.
import "model.flex";

fn aw_supported(){
    return cu_single_chat() && !cu_thread_open() && !cu_session_loading() &&
        (!cu_desktop() || !cws_show_docks());
}
fn aw_native(){return !cu_desktop() && h_equal(cu_s("mini_open"),"@native") && h_len(cu_s("window_host"));}
fn aw_browser(){return aw_native() && (h_equal(cu_s("window_host"),"preview") || h_equal(cu_s("window_host"),"browser"));}
// A hidden tab has no native slot. Only its caption and position belong to
// the chat UI. A finished tab with a result uses its existing message card.
fn aw_shortcut(){return !cu_desktop() && h_len(cu_s("browser_shortcut")) && !mini_open() && aw_supported();}
fn aw_forget_shortcut(){cu_set("browser_shortcut","");cu_set("browser_anchor","");return 0;}
fn aw_mode(name){return h_equal(cu_s("window_mode"),name) && aw_supported() && mini_open();}
fn aw_inline(){return aw_mode("inline");}
fn aw_float(){return aw_mode("float");}
fn aw_full(){return aw_mode("full");}
fn aw_attached(){return aw_inline() || aw_float() || aw_full();}
// A local countdown has its own request card outside the model transcript.
// Refer to that card directly instead of borrowing the previous user message.
fn aw_timer_card(){return h_equal(cu_s("window_anchor"),"timer") && h_equal(cu_s("mini_open"),"pomodoro");}
// Let the current reply grow below its app. Resume following the transcript
// on the next message so a stream of tool updates cannot hide the controls.
fn aw_follow(){
    if !aw_inline(){return 1;}
    if cu_n("card_offset"){return 0;}
    let rows=cu_a("cards");let i=j_count(rows);let key=cu_s("window_anchor");
    while i>0{
        i=i-1;let card=j_at(rows,i);
        if h_equal(key,cu_k("card-",i)){return 0;}
        if !cj_int(card,"thread_id") && h_equal(cj_text(card,"kind"),"user"){return 1;}
    }
    return 0;
}
fn aw_limit(value,low,high){
    if value<low{value=low;}if value>high{value=high;}return value;
}
fn aw_space(){
    if cu_desktop(){return cu_main_width();}
    let width=cu_n("viewport_width");if !width{return 390;}return width;
}
fn aw_vertical(){let height=cu_n("viewport_height");if !height{return 760;}return height;}
fn aw_inline_width(){
    if cu_desktop(){return cu_content_width()-2*cu_gutter();}
    return aw_space()-30;
}
fn aw_height(){
    if aw_float(){return cj_int(cj_get(cu_state,"window_bounds"),"height");}
    if aw_inline(){
        let limit=520;if aw_native(){limit=640;}
        let visible=cu_n("chat_height");
        if !cu_desktop() && visible>0 && limit>visible-12{limit=aw_limit(visible-12,186,limit);}
        return aw_limit(aw_vertical()*56/100,272,limit);
    }
    return -1;
}
fn aw_width(){
    if aw_float(){return cj_int(cj_get(cu_state,"window_bounds"),"width");}
    return -1;
}
// Recalculate against the available chat pane, including keyboard, rotation
// and sidebar changes. Keep the requested bounds so a temporary inset does
// not permanently shrink the user's window.
fn aw_fit(){
    if !aw_float(){return 0;}
    let maxw=aw_space();let maxh=aw_vertical();
    let box=cj_get(cu_state,"window_rect");
    let w=aw_limit(maxw-32,302,498);let h=aw_limit(maxh*60/100,316,536);
    if cu_desktop() && (cu_n("box_running") || cu_n("media_video")){w=620;}
    if box{w=cj_int(box,"width");h=cj_int(box,"height");}
    w=aw_limit(w,292,maxw);h=aw_limit(h,238,maxh);
    let x=maxw-w-16;let y=56;
    if maxw-w<32{x=(maxw-w)/2;}
    if !cu_desktop(){y=72;}
    if box{x=cj_int(box,"x");y=cj_int(box,"y");}
    let bounds=j_object();
    j_set(bounds,"x",j_int(aw_limit(x,0,maxw-w)));j_set(bounds,"y",j_int(aw_limit(y,0,maxh-h)));
    j_set(bounds,"width",j_int(w));j_set(bounds,"height",j_int(h));
    j_set(cu_state,"window_bounds",bounds);return 0;
}
fn aw_frame(request){
    if !aw_float() || !h_equal(cu_s("page"),"chat"){return 0;}
    let box=cj_get(request,"bounds");if !box || j_kind(box)!=4{return 0;}
    let keys=j_parse("[\"x\",\"y\",\"width\",\"height\"]");let i=0;
    while i<4{
        let v=cj_get(box,j_value(j_at(keys,i)));
        if !v || j_kind(v)!=1 || j_value(v)<0 || j_value(v)>65536{return 0;}
        i=i+1;
    }
    j_set(cu_state,"window_rect",box);aw_fit();return 0;
}
fn aw_forget(){
    cu_set("window_mode","");cu_set("window_anchor","");cu_set("window_host","");cu_set("window_title","");
    return 0;
}
fn aw_return_page(){
    // Paging counts main-lane cards, including folded activity. A reply
    // in a thread does not move the message within that lane.
    let rows=cu_a("cards");let i=j_count(rows);let newer=0;
    let anchor=cu_s("window_anchor");
    while i>0{
        i=i-1;
        if h_equal(anchor,cu_k("card-",i)){
            let offset=0;if newer>=40{offset=newer-39;}
            cu_int("card_offset",offset);return 0;
        }
        if !cj_int(j_at(rows,i),"thread_id"){newer=newer+1;}
    }
    cu_int("card_offset",0);return 0;
}
// Card keys use the index in the full transcript, even when thread replies
// are removed from the main lane or tool activity is folded into a panel.
fn aw_anchor(from_chat){
    let cards=cu_a("cards");let i=j_count(cards);let anchor="";
    while i>0{
        i=i-1;let card=j_at(cards,i);let kind=cj_text(card,"kind");
        if !cj_int(card,"thread_id") && (h_equal(kind,"user") || (!from_chat && h_equal(kind,"assistant"))){
            anchor=cu_k("card-",i);i=0;
        }
    }
    if !h_len(anchor){anchor="start";}
    cu_set("window_anchor",anchor);return aw_return_page();
}
fn aw_link(){
    if !aw_supported(){return 0;}
    aw_anchor(1);cu_set("window_mode","inline");return 0;
}
fn aw_host(request){
    if cu_desktop(){return 0;}
    let kind=cj_text(request,"host");
    if h_equal(kind,"shortcut"){
        let label=cu_clip(cj_text(request,"title"),80);
        if !h_len(label){return aw_forget_shortcut();}
        if h_len(cu_s("browser_shortcut")){cu_set("browser_shortcut",label);}
        return 0;
    }
    if !h_len(kind){
        if aw_browser() && cj_int(request,"shortcut"){
            if !h_len(cu_s("window_anchor")){aw_anchor(0);}
            cu_set("browser_anchor",cu_s("window_anchor"));cu_set("browser_shortcut",cu_s("window_title"));
        }
        if aw_native(){cu_set("mini_open","");aw_forget();}
        return 0;
    }
    if !h_equal(kind,"browser") && !h_equal(kind,"preview") && !h_equal(kind,"app"){return 0;}
    cu_set("mini_open","@native");cu_set("window_host",kind);cu_set("window_title",cu_clip(cj_text(request,"title"),80));
    if aw_browser() && h_len(cu_s("browser_shortcut")) && aw_supported(){
        cu_set("window_anchor",cu_s("browser_anchor"));cu_set("window_mode","inline");aw_return_page();
    }else if cj_int(request,"inline"){aw_link();}else{cu_set("window_mode","");cu_set("window_anchor","");}
    if aw_browser(){aw_forget_shortcut();}
    return 0;
}
fn aw_action(action,key){
    let none=cu_command("none");
    if !aw_supported() || !h_equal(cu_s("page"),"chat"){return none;}
    if h_equal(action,"window_hide") && aw_browser(){return cu_command("hide_browser");}
    if h_equal(action,"window_restore") && aw_shortcut(){return cu_command("restore_browser");}
    if h_equal(action,"window_timer") && mini_timer_visible() && !mini_open(){
        mini_launch("pomodoro");cu_set("window_anchor","timer");cu_set("window_mode","float");return cu_command("hide_keyboard");
    }
    if !mini_open(){return none;}
    if h_equal(action,"window_detach") || h_equal(action,"window_dock") || h_equal(action,"window_expand"){
        if !h_len(cu_s("window_anchor")){
            if h_equal(cu_s("mini_open"),"pomodoro") && mini_timer_visible(){cu_set("window_anchor","timer");}
            else{aw_anchor(0);}
        }
        if h_equal(action,"window_detach"){cu_set("window_mode","float");}
        else if h_equal(action,"window_expand"){cu_set("window_mode","full");}
        else{
            if aw_timer_card(){
                if mini_timer_visible(){cu_int("card_offset",0);return mini_close();}
                aw_anchor(0);
            }
            cu_set("window_mode","inline");aw_return_page();
        }
        return cu_command("hide_keyboard");
    }
    return none;
}
