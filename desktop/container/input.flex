// Local takeover. Use the same input channel but keep human keystrokes out
// of the chat reducer, navigation snapshots, history and the model.
global cd_box_motion=0;
global cd_box_next_motion=0;
global cd_box_x=0;
global cd_box_y=0;
fn cd_box_surface(source){
    return h_equal(source,"resource:collie/stream/container") || h_equal(source,"resource:collie/stream/android");
}
fn cd_box_input(op,a,b,text){
    if !cd_box_painted || !cd_box_generation || load64(cd_box_shared+16)!=cd_box_generation{return 1;}
    let c=j_object();j_set(c,"kind",j_string("box_input"));j_set(c,"chat_session",j_string(cd_box_session));
    j_set(c,"op",j_int(op));j_set(c,"a",j_int(a));j_set(c,"b",j_int(b));j_set(c,"text",j_string(text));
    cd_send(cd_box_tag(c));return 1;
}
fn cd_box_flush_move(){
    if cd_box_motion && cd_box_manual && gui_ticks()>=cd_box_next_motion{
        cd_box_motion=0;cd_box_next_motion=gui_ticks()+32;cd_box_input(1,cd_box_x,cd_box_y,"");
    }
    return 0;
}
fn cd_box_point(node,x,y){
    if ud_at(x,y)!=node{return 0;}
    // Fit inside the texture bounds just like the desktop image painter.
    let width=960;let height=540;if cd_box_phone{width=540;height=960;}
    let w=load64(node+80);let h=load64(node+88);let dw=w;let dh=w*height/width;
    if dh>h{dh=h;dw=h*width/height;}
    x=x-load64(node+64)-(w-dw)/2;y=y-load64(node+72)-(h-dh)/2;
    if x<0 || y<0 || x>=dw || y>=dh{return 0;}
    cd_box_x=x*width/dw;cd_box_y=y*height/dh;return 1;
}
fn cd_box_key(code,mods){
    let ctrl=(mods&192)!=0;let alt=(mods&768)!=0;let shift=(mods&3)!=0;
    let key=0;
    if (ctrl || alt) && code>=4 && code<=29{key=h_slice("abcdefghijklmnopqrstuvwxyz"+code-4,1);}
    if (ctrl || alt) && code>=30 && code<=39{key=h_slice("1234567890"+code-30,1);}
    if code==40 || code==88{key="enter";}if code==41{key="esc";}if code==42{key="backspace";}
    if code==43{key="tab";}if code==73{key="Insert";}if code==74{key="Home";}if code==75{key="pageup";}
    if code==76{key="Delete";}if code==77{key="End";}if code==78{key="pagedown";}
    if code==79{key="Right";}if code==80{key="Left";}if code==81{key="Down";}if code==82{key="Up";}
    if code>=58 && code<=69{key=h_cat("F",h_int(code-57));}
    if !key{return 1;}
    if shift{key=h_cat("shift+",key);}if alt{key=h_cat("alt+",key);}if ctrl{key=h_cat("ctrl+",key);}
    return cd_box_input(4,0,0,key);
}
fn cd_box_text(text,n){
    if !n || n>512{return 1;}
    let i=0;while i<n{let c=load8(text+i);if c<32 || c==127 || (!cd_box_phone && c>126){return 1;}i=i+1;}
    return cd_box_input(5,0,0,h_slice(text,n));
}
// Toolkit events normally disable text input on an image. While the user
// owns the shared surface, keep its keyboard enabled across button releases,
// mouse motion and window updates, just as for a local editor.
fn cd_box_keyboard(){
    if cd_box_armed && cd_box_manual && !ud_focus_scope && !ud_ime_suspended &&
        ud_focus && ud_enabled(ud_focus) && cd_box_surface(ud_s(ud_focus,"source")){
        gui_text_focus(ud_window,load64(ud_focus+192));
    }
    return 0;
}
fn cd_box_event(event){
    if !cd_box_manual || !cd_box_armed || !cd_box_painted || ud_focus_scope{return 0;}
    let node=ud_find("media-surface");if !node && cd_box_chat{node=ud_find(cm_key(cd_box_chat,"media-surface"));}
    if !node || !ud_enabled(node) || !cd_box_surface(ud_s(node,"source")){return 0;}
    let kind=gui_event_kind(event);
    if cd_box_device && cd_box_drag{
        if kind==GUI_FOCUS && !gui_event_code(event){cd_box_drag=0;}
        if kind==GUI_MOUSE_UP && gui_event_button(event)==1{
            let start=cd_box_drag-1;cd_box_drag=0;
            if !cd_box_point(node,gui_event_x(event),gui_event_y(event)){return 1;}
            let dx=cd_box_x-(start>>10);let dy=cd_box_y-(start&1023);
            if dx*dx+dy*dy<64{return cd_box_input(2,start>>10,start&1023,"");}
            return cd_box_input(8,start,cd_box_x*1024+cd_box_y,"");
        }
    }
    if kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_MOVE{
        let x=gui_event_x(event);let y=gui_event_y(event);
        if !cd_box_point(node,x,y){return 0;}
        if kind==GUI_MOUSE_MOVE{cd_box_motion=!cd_box_phone;return 0;}
        ud_pointer_x=x;ud_pointer_y=y;ud_set_focus(node);gui_text_focus(ud_window,load64(node+192));
        cd_box_motion=0;
        if gui_event_button(event)==1{
            if cd_box_device{cd_box_drag=1+cd_box_x*1024+cd_box_y;return 1;}
            return cd_box_input(2,cd_box_x,cd_box_y,"");
        }
        if !cd_box_phone && gui_event_button(event)==3{return cd_box_input(2,cd_box_x,cd_box_y,"right");}
        return 1;
    }
    if kind==GUI_WHEEL && cd_box_point(node,ud_pointer_x,ud_pointer_y){
        cd_box_motion=0;if !cd_box_phone{cd_box_input(1,cd_box_x,cd_box_y,"");}
        let delta=-gui_event_dy(event);if delta< -12{delta=-12;}if delta>12{delta=12;}
        if delta{if cd_box_phone{delta=(delta>0)-(delta<0);}cd_box_input(3,delta,0,"");}return 1;
    }
    if ud_focus!=node{return 0;}
    if kind==GUI_FOCUS && !gui_event_code(event){ud_set_focus(0);return 0;}
    if kind==GUI_KEY_UP{return 1;}
    if kind==GUI_KEY_DOWN{
        if cd_box_phone{
            // Erase only from a focused editor. Never translate Backspace
            // into Android's system Back action.
            if gui_event_code(event)==42 && !(gui_event_modifiers(event)&4032){return cd_box_input(5,1,0,"");}
            if cd_box_device && !(gui_event_modifiers(event)&4032){
                if gui_event_code(event)==40 || gui_event_code(event)==88{return cd_box_input(7,6,0,"");}
                if gui_event_code(event)==41{return cd_box_input(7,2,0,"");}
            }
            return 1;
        }
        return cd_box_key(gui_event_code(event),gui_event_modifiers(event));
    }
    if kind==GUI_TEXT{return cd_box_text(gui_event_text(event),h_len(gui_event_text(event)));}
    if kind==GUI_IME{
        let p=gui_ime_data(gui_event_code(event));
        if p && load64(p+8)==gui__ime_epoch && !load64(p+80){cd_box_text(load64(p+96),load64(p+64));}
        return 1;
    }
    return 0;
}
