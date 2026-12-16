// Plain integer coordinates are in the guest's 960 by 540 display.
// desktop_view appends a screen image to this program's next tool result.
fn desktop_input(op,a,b,text){
    let r=db_request("container_input");db_add(r,db_int(op));db_add(r,db_int(a));
    db_add(r,db_int(b));db_add(r,db_text(text));return db_word(db_rpc(r));
}
fn desktop_move(x,y){return desktop_input(1,x,y,"");}
fn desktop_click(x,y){return desktop_input(2,x,y,"");}
fn desktop_scroll(steps){return desktop_input(3,steps,0,"");}
fn desktop_key(name){return desktop_input(4,0,0,name);}
fn desktop_type(text){return desktop_input(5,0,0,text);}
fn desktop_view(delay_ms){return desktop_input(6,delay_ms,0,"");}
