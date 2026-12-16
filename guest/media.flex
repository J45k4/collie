// Read bounded intervals from workspace files. Only observations leave the VM.
fn media_view(op,path,start_ms,duration_ms,frames){
    let r=db_request(op);db_add(r,db_text(path));db_add(r,db_int(start_ms));
    db_add(r,db_int(duration_ms));db_add(r,db_int(frames));return db_word(db_rpc(r));
}
fn listen_audio(path,start_ms,duration_ms){return media_view("listen_audio",path,start_ms,duration_ms,0);}
fn view_video(path,start_ms,duration_ms,frames){return media_view("view_video",path,start_ms,duration_ms,frames);}
