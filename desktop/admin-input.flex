// The private seqpacket socket is inherited only by the desktop service.
// No password is ever submitted through a regular UI event or a JSON packet.
global cd_admin_fd=-1;global cd_admin_page=0;global cd_admin_used=0;
global cd_admin_editing=0;global cd_admin_id=0;global cd_admin_sent=0;global cd_admin_guard=0;
fn cd_admin_connect(args,argc,argv){
    if cd_has_option(argc,argv,"--service"){return 0;}
    let pair=h_take(8);
    if syscall(53,1,0x80805,0,pair,0,0)<0{return 0;}
    cd_admin_fd=load64(pair)&0xffffffff;h_inherit_fd=load64(pair)>>32;
    h_add(args,"--admin-fd");h_add(args,h_int(h_inherit_fd));
    if cd_has_option(argc,argv,"--events") || cd_has_option(argc,argv,"--hidden") || cd_has_option(argc,argv,"--frames"){h_add(args,"--replay");h_add(args,"1");}
    return 0;
}
fn cd_admin_wipe(){
    if cd_admin_page{h_zero(cd_admin_page,4096);}
    cd_admin_used=0;return 0;
}
fn cd_admin_mask(){
    let node=ud_find("admin-password");if !node{return 0;}
    let mask=h_buffer();let i=0;
    while i<cd_admin_used{
        if (load8(cd_admin_page+9+i)&192)!=128{h_text(mask,"•");}
        i=i+1;
    }
    store64(node+152,0);store64(node+144,h_len(ud_content(node)));
    ui_desktop_replace("admin-password",h_data(mask));ud_dirty=1;return 0;
}
fn cd_admin_decide(action){
    if cd_admin_fd<0 || !cd_admin_id || cd_admin_sent{return 0;}
    if action==3 && (!cd_admin_page || !cd_admin_used){return 0;}
    let request=h_take(16);let n=9;
    if action==3{request=cd_admin_page;n=n+cd_admin_used;}
    store64(request,cd_admin_id);store8(request+8,action);
    let ok=syscall(44,cd_admin_fd,request,n,0x4040,0,0)==n;
    cd_admin_wipe();cd_admin_mask();cd_admin_sent=ok;
    if !ok{h_print(2,"Collie administrator channel unavailable\n");cd_running=0;}
    return 0;
}
fn cd_admin_focus(request){
    let id=cj_int(request,"id");if id==cd_admin_id{return 0;}
    if cd_admin_editing && !cd_admin_sent{cd_admin_guard=1;}
    cd_admin_editing=0;
    cd_admin_wipe();cd_admin_id=id;cd_admin_sent=0;
    ud_pressed=0;ud_selection_pending=0;ud_paste_cancel();ud_ime_clear();
    if !id{return 0;}
    ui_desktop_focus_scope("admin-panel");
    if cj_int(request,"phase")==1{ui_desktop_focus("admin-deny");}
    else if ud_find("admin-password"){
        if !cd_admin_page{
            let page=alloc(4096);
            if page<=0 || syscall(149,page,4096,0,0,0,0) || syscall(28,page,4096,16,0,0,0) || syscall(28,page,4096,18,0,0,0){
                if page>0{syscall(11,page,4096,0,0,0,0);}cd_admin_decide(2);return 0;
            }
            cd_admin_page=page;
        }
        cd_admin_editing=1;ui_desktop_focus("admin-password");cd_admin_mask();
    }else{ui_desktop_focus("admin-cancel");}
    return 0;
}
fn cd_admin_append(text,n){
    if !text || n<=0{return 0;}
    if !cd_admin_sent && cd_admin_page && ud_focus && ud_focus==ud_find("admin-password") && !ud_ime_suspended{
        let i=0;while i<n && load8(text+i)>=32 && load8(text+i)!=127{i=i+1;}
        if i==n && n<=255-cd_admin_used{h_copy(cd_admin_page+9+cd_admin_used,text,n);cd_admin_used=cd_admin_used+n;cd_admin_mask();}
    }
    h_zero(text,n);return 0;
}
fn cd_admin_ime(event,accept){
    let p=gui_ime_data(gui_event_code(event));if !p{return 0;}
    let commit=load64(p+96);let size=load64(p+64);
    if accept && load64(p+8)==gui__ime_epoch && !load64(p+80){cd_admin_append(commit,size);}
    else{h_zero(commit,size);}
    h_zero(load64(p+104),load64(p+72));return 0;
}
fn cd_admin_event(event){
    let kind=gui_event_kind(event);
    if !cd_admin_id{
        // If a remote denial or timeout closed the field during typing, don't
        // let the rest of the password land in a conversation or terminal.
        if !cd_admin_guard{return 0;}
        if kind==GUI_MOUSE_DOWN || (kind==GUI_KEY_DOWN && gui_event_code(event)==GUI_KEY_ESCAPE){cd_admin_guard=0;return kind==GUI_KEY_DOWN;}
        if kind==GUI_TEXT{let text=gui_event_text(event);h_zero(text,h_len(text));return 1;}
        if kind==GUI_IME{cd_admin_ime(event,0);return 1;}
        return kind==GUI_KEY_DOWN || kind==GUI_CLIPBOARD;
    }
    if kind==GUI_CLOSE || kind==GUI_QUIT || kind==GUI_RESIZE{return 0;}
    if kind==GUI_TEXT{let text=gui_event_text(event);cd_admin_append(text,h_len(text));return 1;}
    if kind==GUI_IME{cd_admin_ime(event,1);return 1;}
    if kind==GUI_CLIPBOARD{return 1;}
    if kind==GUI_FOCUS && !gui_event_code(event){cd_admin_wipe();cd_admin_mask();}
    if kind==GUI_KEY_DOWN{
        let code=gui_event_code(event);
        if code==GUI_KEY_ESCAPE{cd_admin_decide(2);return 1;}
        if ud_focus && ud_focus==ud_find("admin-password"){
            if code==42 && cd_admin_used{
                let end=cd_admin_used;cd_admin_used=cd_admin_used-1;
                while cd_admin_used && (load8(cd_admin_page+9+cd_admin_used)&192)==128{cd_admin_used=cd_admin_used-1;}
                h_zero(cd_admin_page+9+cd_admin_used,end-cd_admin_used);cd_admin_mask();
            }
            if code==40 || code==88{cd_admin_decide(3);return 1;}
            if code!=43{return 1;}
        }
        if code!=43 && code!=40 && code!=88 && code!=44{return 1;}
    }
    let input=ui_desktop_event(event);
    if input && h_equal(cj_text(input,"type"),"click") && cj_int(input,"action_id")==cd_admin_id{
        let action=cj_text(input,"action");
        if h_equal(action,"admin_deny"){cd_admin_decide(2);}
        if h_equal(action,"admin_approve"){cd_admin_decide(1);}
        if h_equal(action,"admin_submit"){cd_admin_decide(3);}
    }
    return 1;
}
