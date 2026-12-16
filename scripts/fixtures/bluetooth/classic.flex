// BR/EDR for a single peer on the private Android emulator controller.
// When pairing is requested the link key stays in memory until exit.
import "acl.flex";
global br_channels=0;
global br_key=0;
global br_device=0;
global br_id=0;
global br_security=0;
global br_encrypted=0;
global br_auth=0;
global br_authenticated=0;
global br_encrypt=1;
global br_link=0;
global br_role=1;
global br_trace=0;
global br_hid=0;
global br_nonbonding=0;

fn br_et(name){
    if br_trace{qa_line(h_cat3("HCI ",name,h_cat(" ",cj_text(hc_state,"phase"))));}
}
fn br_log(direction,code){
    if !cj_get(hc_state,"hci_trace"){return 0;}
    let list=j_need(hc_state,"hci_trace");let item=qa_str(j_object(),"direction",direction);
    qa_str(item,"phase",cj_text(hc_state,"phase"));qa_num(item,"opcode",code);
    if lc_handle>=0{qa_num(item,"connection_handle",lc_handle);}
    // Keep diagnostics bounded, and never serialize packet contents or keys.
    if j_count(list)>=240{
        let copy=j_array();let i=1;while i<240{j_push(copy,j_at(list,i));i=i+1;}
        list=copy;j_set(hc_state,"hci_trace",list);
    }
    j_push(list,item);
}
fn br_cmd(op,args){br_log("send",op);return hc_cmd(op,args);}
fn br_code(){
    br_id=br_id+1;if br_id>255{br_id=1;}return br_id;
}
fn br_slot(psm){
    hc_require(psm==1 || psm==3 || psm==17 || psm==19,"Unsupported test channel");
    return br_channels+psm*32;
}
fn br_remote(psm){return load64(br_slot(psm));}
fn br_ready(psm){return load64(br_slot(psm)+8)==3;}
fn br_send(psm,hex){
    hc_require(br_ready(psm) && br_remote(psm)>=64,"Channel not connected");lc_hex(br_remote(psm),hex);
}
fn br_closed(psm){
    let ready=br_ready(psm);h_zero(br_slot(psm),32);
    if ready{br_on_close(psm);}
}
fn br_confirm(psm,flag){
    let slot=br_slot(psm);let flags=load64(slot+8);
    store64(slot+8,flags|flag);
    if flags!=3 && br_ready(psm){br_on_open(psm);}
}
fn br_sig(op,id,body){
    br_log("l2cap_send",op);
    let header=h_cat3(hc_byte(op),hc_byte(id),hc_word(h_len(body)/2));lc_hex(1,h_cat(header,body));
}
fn br_request(psm){
    let slot=br_slot(psm);hc_require(!br_remote(psm) && !load64(slot+16),"Duplicate channel request");
    let id=br_code();store64(slot+16,id);br_sig(2,id,h_cat(hc_word(psm),hc_word(psm+64)));
}
fn br_release(psm){
    if br_remote(psm){br_sig(6,br_code(),h_cat(hc_word(br_remote(psm)),hc_word(64+psm)));}
}
fn br_configure(psm,remote){
    hc_require(remote>=64,"Invalid remote channel identifier");store64(br_slot(psm),remote);
    br_sig(4,br_code(),h_cat(hc_word(remote),"000001020004"));
}
fn br_signal(op,id,p,n){
    br_log("l2cap_receive",op);
    if op==10 && n==2{
        let type=hc_u16(p);let fields="0100";
        if type==2{fields="000080000000";}if type==3{fields="00000200000000000000";}
        br_sig(11,id,h_cat(hc_word(type),fields));return 0;
    }
    if op==8{br_sig(9,id,h_hex(p,n));return 0;}
    if op==2 && n==4{
        let psm=hc_u16(p);let peer=hc_u16(p+2);let local=psm+64;
        if psm!=1 && !((psm==17 || psm==19) && br_hid) && !(psm==3 && !br_hid){
            br_sig(3,id,h_cat3("0000",hc_word(peer),"02000000"));return 0;
        }
        if br_remote(psm){br_sig(3,id,h_cat3("0000",hc_word(peer),"04000000"));return 0;}
        br_sig(3,id,h_cat3(hc_word(local),hc_word(peer),"00000000"));br_configure(psm,peer);return 0;
    }
    if op==3 && n==8{
        let psm=hc_u16(p+2)-64;let status=hc_u16(p+4);let slot=br_slot(psm);
        hc_require(load64(slot+16)==id,"Wrong L2CAP response ID");
        if status==1{return 0;}hc_require(!status,h_cat("L2CAP refused channel ",h_int(psm)));
        store64(slot+16,0);br_configure(psm,hc_u16(p));return 0;
    }
    if op==4 && n>=4{
        let psm=hc_u16(p)-64;let options="";let i=4;
        while i+2<=n{
            let key=load8(p+i)&127;let size=load8(p+i+1);hc_require(i+2+size<=n,"Invalid L2CAP configuration");
            if key==1 && size==2{store64(br_slot(psm)+24,hc_u16(p+i+2));options=h_hex(p+i,4);}
            i=i+2+size;
        }
        br_sig(5,id,h_cat3(hc_word(br_remote(psm)),"00000000",options));br_confirm(psm,1);return 0;
    }
    if op==5 && n>=6{
        let psm=hc_u16(p)-64;let result=hc_u16(p+4);if result==4{return 0;}
        hc_require(!result,h_cat("Channel configuration refused ",h_int(result)));br_confirm(psm,2);return 0;
    }
    if (op==6 || op==7) && n==4{
        let psm=hc_u16(p)-64;
        if op==6{br_sig(7,id,h_hex(p,4));}else{psm=hc_u16(p+2)-64;}
        br_closed(psm);return 0;
    }
    if op!=1 && op!=9 && op!=11{br_sig(1,id,"0000");}return 0;
}
fn br_signals(){
    let i=0;while i+4<=lc_length{
        let p=lc_payload+i;let len=hc_u16(p+2);hc_require(i+4+len<=lc_length,"Short L2CAP command");
        br_signal(load8(p),load8(p+1),p+4,len);i=i+4+len;
    }
}
fn br_connect(address){
    let bytes=h_unhex(h_replace(address,":",""));let remote=h_hex(hc_invert(bytes,6),6);
    br_role=0;br_device=remote;br_cmd(0x0405,h_cat(remote,"18cc0100000001"));
}
fn br_secure(){
    if !br_encrypted && !br_auth{
        br_auth=1;
        qa_flag(br_link,"authentication_requested",1);hc_save();
        br_cmd(0x0411,hc_word(lc_handle));
    }
}
fn br_connected(p){
    hc_require(!load8(p),h_cat("Could not establish virtual link ",hc_byte(load8(p))));
    lc_up(hc_u16(p+1),p+3);br_device=lc_peer;br_encrypted=load8(p+10)!=0;br_auth=0;br_authenticated=br_encrypted;
    qa_flag(hc_state,"acl_connected",1);let address=hc_address(p+3);let peers=cj_array(hc_state,"acl_peers");j_push(peers,j_string(address));
    br_link=qa_str(j_object(),"peer",address);qa_num(br_link,"role",br_role);qa_flag(br_link,"encrypted",br_encrypted);
    qa_flag(br_link,"authentication_requested",0);
    qa_flag(br_link,"authentication_complete_observed",0);
    j_push(cj_array(hc_state,"acl_links"),br_link);hc_save();
    if br_security && j_count(peers)>1{br_secure();}
}
fn br_controller(op,p,n){
    br_log("receive",op);if br_trace{br_et(hc_byte(op));}
    if op==4 && n>=10{
        let peer=h_hex(p,6);
        if br_device && !h_equal(peer,br_device){br_cmd(0x040a,h_cat(peer,"0f"));return 0;}
        br_device=peer;br_role=1;br_cmd(0x0409,h_cat(peer,"01"));
    }
    if op==3 && n>=11{br_connected(p);return -1;}
    if op==5 && n>=4 && lc_handle==hc_u16(p+1){
        lc_handle=-1;br_encrypted=0;br_auth=0;
        br_closed(1);br_closed(3);br_closed(17);br_closed(19);
        j_push(cj_array(hc_state,"acl_disconnections"),j_int(load8(p+3)));hc_save();return -2;
    }
    if op==23 && n==6{
        let peer=h_hex(p,6);
        if br_key && h_equal(peer,br_device){br_cmd(0x040b,h_cat(peer,br_key));}
        else{br_cmd(0x040c,peer);}
    }
    if op==24 && n>=23 && h_equal(br_device,h_hex(p,6)){
        br_key=h_hex(p+6,16);
        // HCI Link Key Notification ends with the public key type. The key
        // itself stays private to this process and never enters a receipt.
        if br_link{qa_num(br_link,"link_key_type",load8(p+22));hc_save();}
    }
    if op==49 && n==6 && h_equal(br_device,h_hex(p,6)){
        // NoInputNoOutput, no OOB data. Just Works peers can encrypt
        // without requesting a persistent pairing on the test device.
        let caps="030004";if br_nonbonding{caps="030000";}
        br_cmd(0x042b,h_cat(br_device,caps));
    }
    if op==51 && n>=10 && h_equal(br_device,h_hex(p,6)){br_cmd(0x042c,br_device);}
    if op==6 && n==3 && hc_u16(p+1)==lc_handle{
        qa_flag(br_link,"authentication_complete_observed",1);hc_save();
        if !br_auth{return 0;}
        hc_require(!load8(p),"Simulator authentication failed");br_authenticated=1;
        if br_encrypt && !br_encrypted{br_cmd(0x0413,h_cat(hc_word(lc_handle),"01"));}
    }
    if (op==8 || op==89) && n>=4 && hc_u16(p+1)==lc_handle{
        hc_require(!load8(p),"Simulator encryption failed");br_encrypted=load8(p+3)!=0;
        qa_flag(hc_state,"encrypted",br_encrypted);qa_flag(br_link,"encrypted",br_encrypted);
        if br_auth && br_encrypted{qa_flag(br_link,"host_security_completed",1);}hc_save();
    }
    return 0;
}
fn br_event(ms){
    let op=hc_event(ms);if !op{return 0;}
    if op!=256{return br_controller(op,hc_data,hc_len);}
    let cid=lc_receive(hc_data,hc_len);if !cid{return 0;}
    if cid==1{br_signals();return 0;}
    if cid>=64 && (cid==65 || cid==67 || cid==81 || cid==83){return cid-64;}return 0;
}
fn br_init(name,hid){
    br_hid=hid;br_trace=qa_arg("--trace");br_channels=h_zero(h_take(20*32),20*32);lc_start(0);
    br_cmd(0x0c56,"01");br_cmd(0x0c24,"0c0100");let text=h_hex(name,h_len(name));
    let zero=h_zero(h_take(256),256);br_cmd(0x0c13,h_cat(text,h_hex(zero,248-h_len(name))));
    let eir=hc_ad(9,text);br_cmd(0x0c52,h_cat3("00",eir,h_hex(zero,240-h_len(eir)/2)));
    br_cmd(0x0c1a,"03");qa_str(hc_state,"name",name);
}
