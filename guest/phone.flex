// Access only the session shared with the current desktop chat.
fn phone_input(op,x,y,text){
    let r=db_request("phone_input");db_add(r,db_int(op));db_add(r,db_int(x));
    db_add(r,db_int(y));db_add(r,db_text(text));return db_word(db_rpc(r));
}
fn phone_view(delay_ms){return phone_input(6,delay_ms,0,"");}
// Return one view. Intermediate readiness samples stay on the desktop.
fn phone_view_ready(max_wait_ms){return phone_input(6,max_wait_ms,1,"");}
fn phone_tap(x,y){return phone_input(2,x,y,"");}
fn phone_scroll(direction){return phone_input(3,direction,0,"");}
fn phone_click(label){return phone_input(4,0,0,label);}
fn phone_type(text){return phone_input(5,0,0,text);}
// These controls require a separate device grant on both ends.
fn phone_home(){return phone_input(7,1,0,"");}
fn phone_back(){return phone_input(7,2,0,"");}
fn phone_recents(){return phone_input(7,3,0,"");}
fn phone_notifications(){return phone_input(7,4,0,"");}
fn phone_quick_settings(){return phone_input(7,5,0,"");}
fn phone_enter(){return phone_input(7,6,0,"");}
fn phone_open_app(name){return phone_input(7,7,0,name);}
fn phone_set_text(text){return phone_input(5,2,0,text);}
fn phone_swipe(x1,y1,x2,y2){
    if x1<0 || x1>=540 || y1<0 || y1>=960 || x2<0 || x2>=540 || y2<0 || y2>=960 || (x1==x2 && y1==y2){
        return phone_input(8,-1,-1,"");
    }
    return phone_input(8,x1*1024+y1,x2*1024+y2,"");
}
