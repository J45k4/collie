// Native Android has its own conversation and VM. A model grant authorizes
// only these fixed requests. It cannot reach the browser command surface.
// Each slot lives below wb_floor. Only owned bytes survive an arena reset.
// 0 phase (1 checking, 2 uploading, 3 reading, 4 final), 8 held HTTP request,
// 16 idle deadline, 24 poll deadline, 32 upload/reply buffer, 40 used, 48 size,
// 56 grant check, 64 ticket, 104 grant digest, 176 absolute deadline.
global wm_slots=0;
global wm_attempt=0;
global WM_CAP=8388608;
global WM_SLOT=184;
fn wm_init(){wm_slots=h_zero(h_take(4*WM_SLOT),4*WM_SLOT);}
fn wm_slot(ticket){
    let i=0;while i<4{
        let slot=wm_slots+i*WM_SLOT;i=i+1;
        if !ticket && !load64(slot){return slot;}
        if ticket && load64(slot) && h_equal(ticket,slot+64){return slot;}
    }
    return 0;
}
fn wm_command(kind,slot){return sh_s(sh_s(j_object(),"kind",kind),"ticket",slot+64);}
fn wm_release(slot){
    if load64(slot+32){syscall(11,load64(slot+32),WM_CAP,0,0,0,0);}
    h_zero(slot,WM_SLOT);return 0;
}
fn wm_abort(slot,status,message){
    if load64(slot)==3{wb_queue(wm_command("phone_cancel",slot));}
    if load64(slot+8){wr_fail(load64(slot+8),status,message);}
    return wm_release(slot);
}
fn wm_valid(slot){return web_check_grant(web_model_cred,slot+104,0);}
fn wm_packet(packet){
    let slot=wm_slot(cj_text(packet,"ticket"));if !slot{return 0;}
    let profile=cj_get(packet,"profile");
    if load64(slot)==1 && profile{
        if !wm_valid(slot){return wm_abort(slot,401,"Link this phone again.");}
        let req=load64(slot+8);
        if !load64(slot+48) || !cj_int(profile,"available"){
            wr_json(req,200,sh_without(profile,"summary_route"));return wm_release(slot);
        }
        store64(slot,2);store64(slot+8,0);store64(slot+16,net_now()+20000);
        store64(slot+32,alloc(WM_CAP));
        return wr_json(req,200,sh_s(profile,"ticket",slot+64));
    }
    let entry=cj_get(packet,"entry");
    if load64(slot)!=3 || !entry{return 0;}
    let line=h_cat(j_dump(entry),"\n");let n=h_len(line);let used=load64(slot+40);
    if used+n>WM_CAP{return wm_abort(slot,502,"Phone is not reading the response fast enough.");}
    h_copy(load64(slot+32)+used,line,n);store64(slot+40,used+n);
    if cj_int(packet,"done"){store64(slot,4);}
    return 0;
}
fn wm_flush(closing){
    if !wm_slots{return 0;}
    let now=net_now();let i=0;
    while i<4{
        let slot=wm_slots+i*WM_SLOT;i=i+1;
        if load64(slot){
            let mark=h_mark();let req=load64(slot+8);
            let send=req && load64(slot)>=3 && (load64(slot+40) || now>=load64(slot+24));
            if closing || now>=load64(slot+16) || now>=load64(slot+176){
                wm_abort(slot,503,"The desktop request ended.");
            }else if send || now>=load64(slot+56){
                store64(slot+56,now+1200);
                if !wm_valid(slot){wm_abort(slot,401,"Link this phone again.");}
                else if send{
                    let n=load64(slot+40);
                    if n{wr_send(req,200,"application/x-ndjson",load64(slot+32),n);}
                    else{wr_send(req,204,"","",0);}
                    if load64(slot)==4{wm_release(slot);}
                    else{store64(slot+8,0);store64(slot+40,0);store64(slot+16,now+20000);}
                }
            }
            h_reset(mark);
        }
    }
    return 0;
}
fn wm_status(req,hash){
    let input=wr_input(req);let size=cj_int(input,"size");
    if !input || size<0 || size>WM_CAP-1024{return wr_fail(req,400,"Invalid model request size.");}
    let slot=wm_slot(0);if !slot{return wr_fail(req,429,"All phone requests are busy.");}
    store64(slot,1);store64(slot+8,req);store64(slot+16,net_now()+5000);
    store64(slot+48,size);store64(slot+176,net_now()+300000);
    h_copy(slot+64,sh_id(),33);h_copy(slot+104,hash,65);
    if !wb_queue(wm_command("phone_status",slot)){return wm_abort(slot,503,"Desktop unavailable.");}
    return 0;
}
fn wm_part(req,slot){
    let used=load64(slot+40);let bytes=wr_get(req,":body");let n=h_len(bytes);
    if load64(slot)!=2 || !n || used+n>load64(slot+48) || !h_equal(wr_get(req,"X-Collie-Offset"),h_int(used)){
        return wr_fail(req,409,"Unexpected request part.");
    }
    let buffer=load64(slot+32);h_copy(buffer+used,bytes,n);used=used+n;store64(slot+40,used);
    if used<load64(slot+48){return wr_send(req,204,"","",0);}
    // No model starts until the last byte. Offsets and tickets are single-use.
    store8(buffer+used,0);let input=wr_decode(buffer);let body=cj_get(input,"body");
    let session=cj_text(input,"session");store64(slot+8,req);
    if !body || j_kind(body)!=4 || !sh_valid(session,100){return wm_abort(slot,400,"Invalid model request.");}
    let cmd=sh_s(wm_command("phone_model",slot),"session",session);j_set(cmd,"body",body);
    if cj_get(input,"summary_route"){
        let route=cj_text(input,"summary_route");
        if !h_starts(route,"desktop:") || !sh_valid(route+8,80){return wm_abort(slot,400,"Invalid summary route.");}
        sh_s(cmd,"summary_route",route);
    }
    if !wb_queue(cmd){return wm_abort(slot,503,"Desktop unavailable.");}
    store64(slot,3);store64(slot+40,0);store64(slot+24,net_now()+10000);return 0;
}
fn wm_route(req,path){
    let mime="application/json";let part=h_equal(path,"/api/models/part");
    if part{mime="application/octet-stream";}
    if !h_equal(wr_get(req,"X-Collie-Phone"),"1") || h_len(wr_get(req,"Origin")) ||
        h_len(wr_get(req,"Sec-Fetch-Site")) || !h_equal(wr_get(req,"Content-Type"),mime){
        return wr_fail(req,403,"Use the native Collie app.");
    }
    if h_equal(path,"/api/models/pair"){
        if h_len(wr_get(req,":body"))>128{return wr_fail(req,400,"Invalid code.");}
        let now=net_now();
        if wm_attempt && now-wm_attempt<750{return wr_fail(req,429,"Wait a moment before trying again.");}
        wm_attempt=now;
        let token=web_exchange_code(web_model_code,web_model_cred,cj_text(wr_input(req),"code"),1);
        if !token{return wr_fail(req,401,"Use a new Android pairing code from the desktop.");}
        wb_queue(sh_s(j_object(),"kind","phone_linked"));
        return wr_json(req,200,sh_s(j_object(),"token",token));
    }
    let header=wr_get(req,"Authorization");let logout=h_equal(path,"/api/models/logout");
    if h_len(header)!=71 || !h_starts(header,"Bearer "){return wr_fail(req,401,"Link this phone.");}
    let hash=web_digest(header+7);
    if !web_check_grant(web_model_cred,hash,logout){return wr_fail(req,401,"Link this phone again.");}
    if logout{
        wb_queue(sh_s(j_object(),"kind","phone_unlinked"));
        return wr_json(req,200,j_object());
    }
    if h_equal(path,"/api/models/status"){return wm_status(req,hash);}
    let slot=wm_slot(wr_get(req,"X-Collie-Ticket"));
    if !slot || !web_matches(hash,slot+104){return wr_fail(req,404,"Request expired.");}
    if h_equal(path,"/api/models/cancel"){
        wm_abort(slot,409,"Cancelled.");return wr_json(req,200,j_object());
    }
    if load64(slot+8){return wr_fail(req,409,"Request in progress.");}
    store64(slot+16,net_now()+20000);
    if part{return wm_part(req,slot);}
    if h_equal(path,"/api/models/next") && load64(slot)>=3{
        store64(slot+8,req);store64(slot+24,net_now()+10000);return 0;
    }
    return wr_fail(req,404,"Unknown model request.");
}
