// An independent ATT client for Collie's Android GATT server. All requests
// go over the emulator controller, including invalid and cancelled writes.
import "bluetooth/acl.flex";
global gc_config=0;
global gc_start=0;
global gc_end=0;
global gc_primary=0;
global gc_other=0;
global gc_slow=0;
global gc_control=0;
global gc_descriptor=0;
global gc_ccc=0;
global gc_update=0;
global gc_kind=0;
global gc_mtu=23;

fn gc_phase(name){qa_str(hc_state,"phase",name);hc_save();}
fn gc_pass(text){j_push(j_need(hc_state,"checks"),j_string(text));hc_save();}
fn gc_id(key){return hc_wire(j_s(gc_config,key));}
fn gc_ad(p,n,wanted){
    let i=0;
    while i<n{
        let size=load8(p+i);if !size || i+size>=n{return 0;}
        let kind=load8(p+i+1);let j=i+2;
        if kind==6 || kind==7{
            while j+16<=i+size+1{if h_bytes(p+j,wanted,16){return 1;}j=j+16;}
        }
        i=i+size+1;
    }
    return 0;
}
fn gc_target(wanted){
    let end=net_now()+25000;
    while net_now()<end && hc_finish{
        if hc_event(200)==62 && hc_len>=2 && load8(hc_data)==2{
            let at=2;let count=load8(hc_data+1);
            while count && at+10<=hc_len{
                let p=hc_data+at;let size=load8(p+8);if at+10+size>hc_len{return 0;}
                hc_add("advertisements");qa_str(hc_state,"last_advertisement",h_hex(p+9,size));hc_save();
                if gc_ad(p+9,size,wanted){qa_str(hc_state,"target",hc_address(p+2));return h_hex(p+1,7);}
                count=count-1;at=at+10+size;
            }
        }
    }
    return 0;
}
fn gc_connect(){
    gc_phase("scanning");hc_scan();let peer=gc_target(h_unhex(gc_id("service")));hc_require(peer,"Test service was not advertised");
    gc_phase("connecting");hc_cmd(0x200c,"0000");hc_cmd(0x200d,h_cat3("6000300000",peer,"00180028000000f40100000000"));
    let end=net_now()+15000;while net_now()<end && hc_finish && lc_handle<0{lc_le(200);}
    hc_require(lc_handle>=0,"Test peripheral did not connect");
}
fn gc_packet(){
    let cid=lc_le(200);hc_require(cid!=-2,"Unexpected peripheral disconnect");if cid!=4 || !lc_length{return 0;}
    let op=load8(lc_payload);
    // Android may simultaneously discover services on this client. Its
    // reverse direction has no local database. Acknowledge it independently.
    if (op==4 || op==6 || op==8 || op==10 || op==16) && lc_length>=3{
        lc_hex(4,h_cat3("01",h_hex(lc_payload,3),"0a"));return 0;
    }
    if op==2 && lc_length==3{lc_hex(4,"030502");return 0;}
    if op==27 || op==29{
        hc_require(lc_length>=3 && hc_u16(lc_payload+1)==gc_primary,"Update for wrong attribute");
        gc_update=h_hex(lc_payload+3,lc_length-3);gc_kind=op;
        if op==29{lc_hex(4,"1e");}return 0;
    }
    return op;
}
fn gc_request(op,args,error){
    lc_hex(4,h_cat(hc_byte(op),args));let end=net_now()+12000;
    while net_now()<end && hc_finish{
        let code=gc_packet();
        if code==1{
            hc_require(lc_length==5 && load8(lc_payload+1)==op,"Error for unexpected request");
            let status=load8(lc_payload+4);if error && status==error{return 0;}
            hc_fail(h_cat3("ATT request ",hc_byte(op),h_cat(" failed with ",hc_byte(status))));
        }
        if code{
            hc_require(code==op+1 && (!error || error==10),h_cat3("Unexpected ATT response ",hc_byte(code),h_cat(" to ",hc_byte(op))));
            return lc_payload+1;
        }
    }
    return hc_fail(h_cat("ATT timeout on opcode ",hc_byte(op)));
}
fn gc_discover_service(){
    let start=1;let wanted=gc_id("service");
    while start<=65535{
        let rows=gc_request(16,h_cat(hc_word(start),"ffff0028"),0);
        let width=load8(rows);hc_require((width==6 || width==20) && lc_length>=width+2,"Invalid service list");
        let i=2;while i+width<=lc_length{
            let row=lc_payload+i;let last=hc_u16(row+2);hc_require(hc_u16(row)>=start && last>=hc_u16(row),"Overlapping service range");
            if width==20 && h_equal(h_hex(row+4,16),wanted){gc_start=hc_u16(row);gc_end=last;return 1;}
            start=last+1;i=i+width;
        }
    }
    return hc_fail("Private test service missing");
}
fn gc_discover(){
    gc_phase("discovering");gc_discover_service();let start=gc_start;let last=gc_end;
    while start<=gc_end{
        let rows=gc_request(8,h_cat3(hc_word(start),hc_word(gc_end),"0328"),10);
        if !rows{start=gc_end+1;}
        else{
            let width=load8(rows);hc_require((width==7 || width==21) && lc_length>=width+2,"Invalid characteristic list");
            let i=2;while i+width<=lc_length{
                let row=lc_payload+i;let declaration=hc_u16(row);let value=hc_u16(row+3);
                hc_require(declaration>=start && value>declaration && value<=gc_end,"Invalid characteristic range");
                if gc_primary && last==gc_end{last=declaration-1;}
                let uuid=h_hex(row+5,width-5);
                if h_equal(uuid,gc_id("characteristic")){if load8(row+2)&8{gc_primary=value;}else{gc_other=value;}}
                if h_equal(uuid,gc_id("slow")){gc_slow=value;}
                if h_equal(uuid,gc_id("control")){gc_control=value;}
                start=declaration+1;i=i+width;
            }
        }
    }
    hc_require(gc_primary && gc_other && gc_other!=gc_primary && gc_slow && gc_control,"Missing or aliased characteristic");
    gc_pass("Real service and distinct duplicate characteristic handles");start=gc_primary+1;
    while start<=last{
        let rows=gc_request(4,h_cat(hc_word(start),hc_word(last)),0);let width=4;if load8(rows)==2{width=18;}
        hc_require(lc_length>=width+2,"Invalid descriptor list");let i=2;
        while i+width<=lc_length{
            let row=lc_payload+i;let uuid=h_hex(row+2,width-2);let handle=hc_u16(row);
            hc_require(handle>=start && handle<=last,"Invalid descriptor handle");
            if h_equal(uuid,"0229"){gc_ccc=handle;}if h_equal(uuid,gc_id("descriptor")){gc_descriptor=handle;}
            start=handle+1;i=i+width;
        }
    }
    hc_require(gc_descriptor && gc_ccc,"Missing descriptors");
}
fn gc_read(handle){
    let out=h_buffer();let row=gc_request(10,hc_word(handle),0);
    while 1{
        h_append(out,row,lc_length-1);hc_require(h_size(out)<=512,"ATT value exceeds 512 bytes");
        if lc_length<gc_mtu{return h_hex(h_data(out),h_size(out));}
        row=gc_request(12,h_cat(hc_word(handle),hc_word(h_size(out))),0);
    }
    return 0;
}
fn gc_write(handle,data){gc_request(18,h_cat(hc_word(handle),data),0);hc_require(lc_length==1,"Unexpected write response");}
fn gc_pattern(multiplier,start){
    let buf=h_take(512);let i=0;while i<512{store8(buf+i,i*multiplier+start);i=i+1;}return h_hex(buf,512);
}
fn gc_prepare(offset,fragment,error){
    let args=h_cat3(hc_word(gc_primary),hc_word(offset),fragment);let reply=gc_request(22,args,error);
    if !error{hc_require(h_equal(h_hex(reply,lc_length-1),args),"Prepared fragment echo mismatch");}
}
fn gc_values(){
    gc_phase("values");
    hc_require(h_equal(gc_read(gc_primary),lc_pattern()) && h_equal(gc_read(gc_other),"7365636f6e64"),"Long reads or duplicate handle mismatch");
    gc_pass("Read Blob spans 512 bytes and preserves the duplicate value");
    hc_require(h_equal(gc_read(gc_descriptor),"00ff815a"),"Wrong initial descriptor");gc_write(gc_descriptor,"6e657700ff");
    hc_require(h_equal(gc_read(gc_descriptor),"6e657700ff"),"Descriptor write changed bytes");gc_pass("Binary descriptor reads and writes preserve zero and high-bit bytes");
    let value=gc_pattern(7,13);let pos=0;while pos<512{
        let count=gc_mtu-5;if count>512-pos{count=512-pos;}
        gc_prepare(pos,h_slice(value+pos*2,count*2),0);pos=pos+count;
    }
    gc_request(24,"01",0);hc_require(h_equal(gc_read(gc_primary),value),"Long write not committed");gc_pass("Prepared fragments commit one complete 512-byte value");
    gc_prepare(0,"63616e63656c6c6564",0);gc_request(24,"00",0);
    hc_require(h_equal(gc_read(gc_primary),value),"Cancelled write committed");gc_pass("Cancelling a prepared write retains the old value");
    gc_prepare(510,"6f766572666c6f77",13);gc_request(24,"00",0);gc_pass("Out-of-range prepared fragment returns ATT invalid length");
    gc_request(10,hc_word(gc_slow),14);hc_require(h_equal(gc_read(gc_primary),value),"Expired read blocked next request");gc_pass("Unanswered read expires with ATT error 14 and service continues");
}
fn gc_subscribe(mode,op,text,value){
    gc_update=0;gc_kind=0;gc_write(gc_ccc,hc_word(mode));gc_write(gc_primary,value);
    let end=net_now()+5000;while !gc_update && net_now()<end{gc_packet();}
    hc_require(gc_kind==op && h_equal(gc_update,value) && h_equal(gc_read(gc_primary),value),"Subscription changed or lost an update");
    gc_write(gc_ccc,"0000");gc_pass(text);
}
fn gc_subscriptions(){
    gc_phase("updates");let reply=gc_request(2,"0502",0);hc_require(lc_length==3 && hc_u16(reply)>=517,"Expected 517-byte MTU");gc_mtu=517;
    gc_subscribe(1,27,"Verified 512-byte notification after CCCD write",gc_pattern(-1,255));
    gc_subscribe(2,29,"Verified 512-byte indication and confirmation",gc_pattern(11,7));
    let value=gc_pattern(17,3);lc_hex(4,h_cat3("52",hc_word(gc_primary),value));
    let i=0;while i<10 && !h_equal(gc_read(gc_primary),value){h_sleep(100);i=i+1;}
    hc_require(i<10,"No-response write did not reach VM");gc_pass("No-response writes reach the VM without a response token");
    i=0;while i<20 && load8(h_unhex(gc_read(gc_control)))<2{h_sleep(100);i=i+1;}
    hc_require(i<20,"Notification completions missing");gc_write(gc_control,"53544f50");lc_disconnect();
    let end=net_now()+5000;while lc_handle>=0 && net_now()<end{lc_le(100);}
    hc_require(lc_handle<0,"Disconnect timeout");gc_pass("Notification completions and acknowledged stop before disconnect");
}
fn main(argc,argv){
    if !hc_args(argc,argv){
        let key=h_unhex("000102030405060708090a0b0c0d0e0f");
        h_assert(gc_ad(h_unhex("0201061107000102030405060708090a0b0c0d0e0f"),21,key) && !gc_ad(h_unhex("11070001"),4,key),"GATT scan matching");
        h_assert(h_equal(gc_pattern(1,0),lc_pattern()),"Read oracle mismatch");return hc_check();
    }
    gc_config=qa_load(qa_opt("--config",""));let state=c_json("{\"ready\":false,\"done\":false,\"error\":null,\"checks\":[],\"phase\":\"starting\",\"advertisements\":0}");
    hc_connect(state,120000);lc_start(1);hc_ready();gc_connect();gc_discover();gc_values();gc_subscriptions();
    qa_flag(hc_state,"done",1);return hc_close();
}
