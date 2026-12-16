// An independent BLE scanner and advertiser on the test emulator's NetSim.
import "bluetooth/hci.flex";
fn lb_match(data,n,wanted){
    let i=0;
    while i<n{
        let len=load8(data+i);if !len || i+1+len>n{return 0;}
        if len==21 && load8(data+i+1)==33 && h_bytes(data+i+2,wanted,20){return 1;}
        i=i+len+1;
    }
    return 0;
}
fn lb_reports(data,n,wanted){
    if n<2 || load8(data)!=2{return 0;}
    let count=load8(data+1);let at=2;
    while count && at+10<=n{
        let row=data+at;let size=load8(row+8);if at+10+size>n{return 0;}
        if lb_match(row+9,size,wanted){
            hc_add("seen");qa_str(hc_state,"seen_address",hc_address(row+2));hc_save();
        }
        count=count-1;at=at+10+size;
    }
    return 0;
}
fn main(argc,argv){
    let run=hc_args(argc,argv);let id=hc_uuid();let wire=hc_wire(id);let payload="ff00815a";
    let packet=h_cat("020106",hc_ad(33,h_cat(wire,"00ff5a81")));let wanted=h_unhex(h_cat(wire,payload));
    if !run{
        let raw=h_unhex(packet);h_assert(lb_match(raw,25,raw+5) && !lb_match(raw,24,raw+5) && !lb_match(raw,25,wanted),"BLE byte matcher");return hc_check();
    }
    let state=c_json("{\"ready\":false,\"seen\":0}");qa_str(state,"service",id);qa_str(state,"packet",packet);qa_str(state,"android_payload",payload);
    hc_connect(state,300000);hc_scan();hc_advertise(packet,0);hc_ready();
    while net_now()<hc_finish{if hc_event(250)==62{lb_reports(hc_data,hc_len,wanted);}}
    return hc_close();
}
