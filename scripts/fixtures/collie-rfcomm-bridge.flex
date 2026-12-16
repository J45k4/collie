// Connect a loopback byte probe to the Android emulator's RFCOMM server.
// The only possible transport is a private virtual controller on localhost.
import "bluetooth/rfcomm.flex";
import "bluetooth/sdp.flex";
global rb_fd=-1;
global rb_closed=0;
global rb_channel=0;
global rb_size=32791;
global rb_cont=0;
global rb_attr=0;
global rb_tid=0;
global rb_uuid=0;
fn rf_connected(){qa_line(h_cat("*** RFCOMM channel open: ",h_int(rf_dlci>>1)));}
fn rf_closed(){rb_closed=1;qa_line("*** RFCOMM channel closed");}
fn rf_receive(data,n){
    hc_require(tcp_write(rb_fd,data,n,net_now()+5000),"Cannot relay incoming bytes to probe");
}
fn rb_query(){
    rb_tid=rb_tid+1;
    let args=h_cat3(sd_seq(h_cat("1c",rb_uuid)),"02003503090004",rb_cont);
    br_send(1,h_cat3("06",sd_word(rb_tid),h_cat(sd_word(h_len(args)/2),args)));
}
fn rb_record(){
    if lc_length<8 || load8(lc_payload)!=7{return sd_reply();}
    let p=lc_payload;let n=sd_size(p+5);
    hc_require(sd_size(p+1)==rb_tid && sd_size(p+3)+5==lc_length && n+8<=lc_length && n+8+load8(p+n+7)==lc_length,"Invalid SDP response");
    hc_require(h_size(rb_attr)+n<=16384 && rb_tid<=32,"Too many SDP continuations");h_append(rb_attr,p+7,n);
    if load8(p+n+7){rb_cont=h_hex(p+n+7,load8(p+n+7)+1);rb_query();return 0;}
    let data=h_data(rb_attr);let i=0;
    while i+5<=h_size(rb_attr){
        if load8(data+i)==25 && !load8(data+i+1) && load8(data+i+2)==3 && load8(data+i+3)==8{
            rb_channel=load8(data+i+4);hc_require(rb_channel>=1 && rb_channel<=30,"Invalid channel number");return 1;
        }
        i=i+1;
    }
    return hc_fail("Android did not register the test UUID");
}
fn rb_tick(end){
    hc_require(net_now()<end && hc_finish,"Bridge deadline");
    let channel=br_event(15);if channel==1{rb_record();}if channel==3{rf_packet(lc_payload,lc_length);}
}
fn rb_connect(target,authenticate){
    let end=net_now()+50000;br_connect(target);while lc_handle<0{rb_tick(end);}
    qa_line(h_cat3("@@@ Bluetooth connection: ",target,h_cat(" self_address=",hc_addr)));
    if authenticate{
        br_secure();while !br_authenticated{rb_tick(end);}qa_line("Bluetooth connection authenticated");
    }else if br_encrypt && !br_encrypted{
        // Modern Android requires encryption before opening RFCOMM even on
        // an insecure listener. Request only encryption on the Netsim link.
        br_cmd(0x0413,h_cat(hc_word(lc_handle),"01"));
    }
    if br_encrypt{
        while !br_encrypted{rb_tick(end);}
        qa_line("Bluetooth connection encrypted");
    }
    // Android also discovers services immediately after pairing. Complete
    // that SDP transaction before initiating the reverse search.
    while br_remote(1){rb_tick(end);}
    br_request(1);while !br_ready(1){rb_tick(end);}
    rb_cont="00";rb_attr=h_buffer();rb_query();while !rb_channel{rb_tick(end);}br_release(1);
    qa_line(h_cat("*** Opening RFCOMM channel ",h_int(rb_channel)));
    rf_dlci=rb_channel*2;rf_client=1;br_request(3);while !rf_open{rb_tick(end);}
}
fn main(argc,argv){
    if !hc_args(argc,argv){h_assert(h_equal(sd_word(0x0123),"0123"),"SDP byte order");return rf_check();}
    let peer=qa_opt("--name","");let target=qa_opt("--target","");let port=h_number(qa_opt("--tcp-port","0"));let id=qa_opt("--uuid","");
    h_assert(h_starts(peer,"Collie RFCOMM inbound bt-in-") && h_len(peer)<100 && h_len(target)==17 && port>=1024 && port<=65535,"Use the private incoming RFCOMM driver");
    h_assert(h_len(h_replace(target,":",""))==12,"Expected a test adapter address");hc_wire(id);rb_uuid=h_replace(id,"-","");
    br_encrypt=qa_arg("--encrypt");let auth=qa_arg("--authenticate");br_nonbonding=!auth;
    hc_connect(c_json("{\"ready\":false}"),240000);br_init(peer,0);
    let listener=tcp_listen("127.0.0.1",h_int(port),1);hc_require(listener>=0,"Cannot listen for local probe");
    hc_ready();qa_line(h_cat("Listening for TCP connections on port ",h_int(port)));
    rb_fd=tcp_accept(listener,net_now()+15000);hc_require(rb_fd>=0,"Missing loopback probe");h_close(listener);
    rb_connect(target,auth);rf_tx=h_take(rb_size);
    while net_now()<hc_finish && !rb_closed{
        if rf_count<rb_size{
            let n=syscall(45,rb_fd,rf_tx+rf_count,rb_size-rf_count,64,0,0);
            if n>0{rf_count=rf_count+n;rf_flush();}else{hc_require(n==-11 || n==-4,"Probe closed before sending its payload");}
        }
        rb_tick(hc_finish);
    }
    h_close(rb_fd);return hc_close();
}
