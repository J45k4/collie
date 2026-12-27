// The floating panel is a normal child of desktop-main. Arrange that same
// subtree before painting so clipping, IME placement and hit testing agree.
// Only the final pointer position needs a reducer transaction.
global cd_aw_x=0;
global cd_aw_y=0;
global cd_aw_width=0;
global cd_aw_height=0;
global cd_aw_grab=0;
global cd_aw_dx=0;
global cd_aw_dy=0;
global cd_aw_reveal=0;

fn cd_aw_release(){
    if cd_aw_grab{gui_pointer_capture(ud_window,0);cd_aw_grab=0;}
    return 0;
}
fn cd_aw_sync(prior,state){
    let mode=cj_text(state,"window_mode");
    if h_equal(mode,"inline") && (!h_equal(cj_text(prior,"window_mode"),mode) ||
        !h_equal(cj_text(prior,"window_anchor"),cj_text(state,"window_anchor")) ||
        (cj_int(prior,"card_offset")!=cj_int(state,"card_offset") && !ud_find("window-original")) ||
        !h_equal(cj_text(prior,"mini_open"),cj_text(state,"mini_open"))){cd_aw_reveal=1;}
    if !h_equal(mode,"float") || !ud_find("window-resize") || !h_equal(cj_text(state,"page"),"chat") ||
        cj_int(cj_get(state,"permission_request"),"request_id") || cj_int(cj_get(state,"admin_request"),"id"){
        cd_aw_release();
    }
    if !cd_aw_grab{
        let b=cj_get(state,"window_bounds");
        cd_aw_x=cj_int(b,"x");cd_aw_y=cj_int(b,"y");cd_aw_width=cj_int(b,"width");cd_aw_height=cj_int(b,"height");
    }
    return 0;
}
fn cd_aw_layout(panel){
    ud_set_scale(ud_device_scale());ud_arrange();
    if panel{
        let host=ud_find("desktop-main");
        if host{ud_layout(panel,load64(host+64)+cd_aw_x,load64(host+72)+cd_aw_y,cd_aw_width,cd_aw_height);}
    }
    return 0;
}
fn cd_aw_event(event){
    let kind=gui_event_kind(event);
    if cd_aw_grab && (ud_focus_scope || kind==GUI_RESIZE || kind==GUI_CLOSE || kind==GUI_QUIT ||
        (kind==GUI_FOCUS && !gui_event_code(event)) || (kind==GUI_KEY_DOWN && gui_event_code(event)==GUI_KEY_ESCAPE)){
        cd_aw_release();let saved=j_parse(cd_state);cd_aw_sync(saved,saved);ud_dirty=1;
        if kind==GUI_KEY_DOWN{return 1;}return 0;
    }
    if kind!=GUI_MOUSE_DOWN && kind!=GUI_MOUSE_MOVE && kind!=GUI_MOUSE_UP{return 0;}
    if ud_focus_scope || !ud_find("window-resize"){return 0;}
    let host=ud_find("desktop-main");if !host{return 0;}
    let x=gui_event_x(event);let y=gui_event_y(event);
    if !cd_aw_grab{
        if kind!=GUI_MOUSE_DOWN || gui_event_button(event)!=1 || ud_pressed || ud_scroll_drag{return 0;}
        // A detach or a drag release can share an event batch with the
        // next press. Hit-test the new bounds even before the next paint.
        if ud_dirty{cd_aw_layout(ud_find("mini-panel"));}
        let hit=ud_action_node(ud_at(x,y));if !hit{return 0;}
        let action=ud_string(load64(hit+16),"action");
        if h_equal(action,"window_drag"){cd_aw_grab=1;cd_aw_dx=x-cd_aw_x;cd_aw_dy=y-cd_aw_y;}
        else if h_equal(action,"window_resize"){cd_aw_grab=2;cd_aw_dx=x-cd_aw_width;cd_aw_dy=y-cd_aw_height;}
        else{return 0;}
        gui_pointer_capture(ud_window,1);return 1;
    }
    ud_pointer_x=x;ud_pointer_y=y;
    let w=load64(host+80);let h=load64(host+88);
    if cd_aw_grab==1{
        cd_aw_x=aw_limit(x-cd_aw_dx,0,w-cd_aw_width);
        cd_aw_y=aw_limit(y-cd_aw_dy,0,h-cd_aw_height);
    }else{
        cd_aw_width=aw_limit(x-cd_aw_dx,292,w-cd_aw_x);
        cd_aw_height=aw_limit(y-cd_aw_dy,238,h-cd_aw_y);
    }
    ud_dirty=1;
    if kind==GUI_MOUSE_UP && gui_event_button(event)==1{
        cd_aw_release();let box=j_object();
        j_set(box,"x",j_int(cd_aw_x));j_set(box,"y",j_int(cd_aw_y));
        j_set(box,"width",j_int(cd_aw_width));j_set(box,"height",j_int(cd_aw_height));
        let req=j_object();j_set(req,"action",j_string("window_frame"));j_set(req,"bounds",box);cd_update(req);
    }
    return 1;
}
fn cd_aw_draw(){
    let floating=ud_find("window-resize");let panel=ud_find("mini-panel");
    if !panel || (!floating && !cd_aw_reveal){cd_aw_reveal=0;return ui_desktop_draw();}
    if floating{cd_aw_layout(panel);}
    else if cd_aw_reveal{
        cd_aw_layout(0);
        let scroll=ud_find("chat-scroll");
        if scroll && ud_find("window-message"){
            let top=load64(panel+72)-load64(scroll+72);let bottom=top+load64(panel+88)-load64(scroll+88);
            if top<0 || bottom>0{
                let delta=top-8;if top>0 && bottom<top{delta=bottom+8;}
                store64(scroll+136,ud_max(0,load64(scroll+136)+delta));
                ud_layout(scroll,load64(scroll+64),load64(scroll+72),load64(scroll+80),load64(scroll+88));
            }
        }
    }
    cd_aw_reveal=0;return ui_desktop_repaint();
}
