// Same-device Android controls. Each successful call queues the screenshot
// for the next model turn. Coordinates refer to that exact 540 x 960 image.
fn phone_view(wait_ms){
    let r=db_request("phone_view");db_add(r,db_int(wait_ms));return db_word(db_rpc(r));
}
fn phone_tap_wait(x,y,wait_ms){
    let r=db_request("phone_tap");
    db_add(r,db_int(x));db_add(r,db_int(y));db_add(r,db_int(wait_ms));return db_word(db_rpc(r));
}
fn phone_swipe_wait(x1,y1,x2,y2,wait_ms){
    let r=db_request("phone_swipe");
    db_add(r,db_int(x1));db_add(r,db_int(y1));db_add(r,db_int(x2));db_add(r,db_int(y2));
    db_add(r,db_int(wait_ms));return db_word(db_rpc(r));
}
fn phone_tap(x,y){return phone_tap_wait(x,y,500);}
fn phone_swipe(x1,y1,x2,y2){return phone_swipe_wait(x1,y1,x2,y2,500);}
