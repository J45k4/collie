// Hold just the browser projection. The local host owns all live tasks.
import "chat.flex";
import "../desktop/client.flex";
import "../desktop/container/frame.flex";
import "../flexscript/libs/image.flex";
global wb_rx=0;
global wb_rxlen=0;
global wb_tx=0;
global wb_txlen=0;
global wb_sent=0;
global wb_floor=0;
global wb_started=0;
global wb_retained=0;
global wb_box_shared=0;
global wb_box_img=0;
global wb_img_ctx=0;
global wb_jpeg=0;
global wb_frame_seq=0;

fn wb_start(home,fixture,auth){
    let fd=box_buffer(BOX_VIDEO_BYTES);
    if fd>=0{
        wb_box_shared=box_map(fd,BOX_VIDEO_BYTES);
        if !wb_box_shared{h_close(fd);fd=-1;}
    }
    h_inherit_fd=-1;h_inherit_fd2=fd;
    let hello=sh_s(j_object(),"view","web");
    if h_count(wr_origins){sh_s(hello,"phone_origin",h_at(wr_origins,0));}
    cl_connect(home,web_data,hello,fixture,auth);
    h_inherit_fd2=-1;if fd>=0{h_close(fd);}
    wb_box_img=alloc(48);
    store64(wb_box_img,960);store64(wb_box_img+8,540);store64(wb_box_img+16,3840);
    store64(wb_box_img+24,0);store64(wb_box_img+32,2073600);store64(wb_box_img+40,0);
    wb_rx=h_take(16777217);wb_tx=h_take(8388608);
    wb_run=sh_id();wb_started=net_now();
    wb_floor=h_mark();wb_view=j_object();
}
fn wb_screen_clear(){
    if wb_jpeg{image_blob_free(wb_jpeg);wb_jpeg=0;}
    return 0;
}
fn wb_screen_pump(){
    if !wb_box_shared || !wb_box_img || !cj_int(wb_view,"box_running"){return 0;}
    let frame=load64(wb_box_shared);
    if !frame || frame==load64(wb_box_shared+8){return 0;}
    if !wb_img_ctx{wb_img_ctx=image_context();}
    if wb_img_ctx{
        store64(wb_box_img+24,box_pixels(wb_box_shared,frame));
        let next=image_encode_jpeg(wb_img_ctx,wb_box_img,76);
        if next{
            if wb_jpeg{image_blob_free(wb_jpeg);}
            wb_jpeg=next;wb_frame_seq=wb_frame_seq+1;
        }
    }
    store64(wb_box_shared+8,frame);
    return wb_jpeg!=0;
}
fn wb_queue(command){
    let line=h_cat(j_dump(command),"\n");let n=h_len(line);
    if wb_sent{
        wb_txlen=wb_txlen-wb_sent;
        if wb_txlen{h_copy(wb_tx,wb_tx+wb_sent,wb_txlen);}
        wb_sent=0;
    }
    if wb_txlen+n>8388608{return 0;}
    h_copy(wb_tx+wb_txlen,line,n);wb_txlen=wb_txlen+n;
    return wb_drain();
}
fn wb_write(command){
    sh_s(command,"chat_session",cj_text(wb_view,"session_id"));sh_n(command,"web_version",wb_version);
    if !wb_queue(command){return 0;}
    wb_pending=net_now();wb_edit=wb_edit+1;wb_rev=wb_rev+1;return 1;
}
fn wb_screen_send(command){
    sh_s(command,"chat_session",cj_text(wb_view,"session_id"));
    return wb_queue(command);
}
fn wb_drain(){
    while wb_sent<wb_txlen{
        let n=syscall(1,cl_socket,wb_tx+wb_sent,wb_txlen-wb_sent,0,0,0);
        if n>0{wb_sent=wb_sent+n;}else if n!=-4{return n== -11;}
    }
    wb_sent=0;wb_txlen=0;return 1;
}
fn wb_packets(){
    let total=0;
    while total<16777216{
        let n=syscall(0,cl_socket,wb_rx+wb_rxlen,16777216-wb_rxlen,0,0,0);
        if n<0{return n== -11 || n== -4;}
        if !n{h_print(2,"The shared host disconnected. Check whether another server is already attached or the account or fixture options differ.\n");return 0;}
        let i=wb_rxlen;let start=0;wb_rxlen=wb_rxlen+n;total=total+n;
        while i<wb_rxlen{
            if load8(wb_rx+i)==10{
                store8(wb_rx+i,0);
                let packet=sj_parse(wb_rx+start);
                if !packet || j_kind(packet)!=4{h_print(2,h_cat3("Invalid host packet (",h_int(i-start)," bytes).\n"));return 0;}
                if h_equal(cj_text(packet,"action"),"phone_reply"){wm_packet(packet);}
                else{wb_packet(packet);}
                start=i+1;
            }
            i=i+1;
        }
        if start{wb_rxlen=wb_rxlen-start;h_copy(wb_rx,wb_rx+start,wb_rxlen);}
        if wb_rxlen>=16777216{return 0;}
    }
    return 1;
}
fn wb_bytes(){
    let p=h_blocks;let bytes=0;
    while p!=wb_floor{bytes=bytes+load64(p+8);p=load64(p);}
    return bytes;
}
fn wb_tick(){
    if !wb_drain(){h_print(2,"Cannot write to the Collie host.\n");return 0;}
    if !wb_packets(){h_print(2,"Cannot read from the Collie host.\n");return 0;}
    if (!wb_seen && net_now()-wb_started>30000) || (wb_loading && net_now()-wb_loading>30000){return 0;}
    if wb_pending && net_now()-wb_pending>20000 && !wb_txlen{
        wb_error("The host did not confirm the action. Check the conversation before retrying.");
    }
    // Measure growth since the last compaction. Large histories can exceed
    // the allowance on their own and must not trigger idle compaction loops.
    if wb_bytes()>wb_retained+12582912{
        let raw=j_dump(wb_view);let len=h_len(raw)+1;let copy=alloc(len);
        h_assert(copy>0,"Cannot compact web state");h_copy(copy,raw,len);
        h_reset(wb_floor);wb_view=sj_parse(copy);syscall(11,copy,len,0,0,0,0);
        h_assert(wb_view,"Web projection failed to compact");
        wb_retained=wb_bytes();
    }
    return 1;
}
fn wb_shutdown(){
    wb_screen_clear();
    if wb_box_img{syscall(11,wb_box_img,48,0,0,0,0);wb_box_img=0;}
    if wb_img_ctx{image_context_free(wb_img_ctx);wb_img_ctx=0;}
    if wb_box_shared{syscall(11,wb_box_shared,BOX_VIDEO_BYTES,0,0,0,0);wb_box_shared=0;}
    return cl_disconnect();
}
