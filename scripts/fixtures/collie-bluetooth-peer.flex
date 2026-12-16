// Independent secure/insecure serial exchange with the Android test APK.
import "bluetooth/rfcomm.flex";
import "bluetooth/sdp.flex";
fn rf_connected(){qa_flag(hc_state,"connected",1);hc_save();}
fn rf_closed(){qa_flag(hc_state,"closed",1);hc_save();}
fn rf_receive(data,n){
    let at=j_n(hc_state,"bytes_received");let i=0;
    hc_require(at+n<=32768,"RFCOMM exceeded 32 KiB");
    while i<n{hc_require(load8(data+i)==((at+i)&255),"Unexpected RFCOMM byte");i=i+1;}
    qa_num(hc_state,"bytes_received",at+n);
    if at+n==32768{
        rf_tx=h_take(32768);i=0;while i<32768{store8(rf_tx+i,i);i=i+1;}rf_count=32768;
    }
    hc_save();
}
fn main(argc,argv){
    if !hc_args(argc,argv){sd_setup(hc_uuid());h_assert(h_has(sd_record,sd_service),"Service UUID missing from SDP");return rf_check();}
    let seconds=h_number(qa_opt("--lifetime","300"));h_assert(seconds>=30 && seconds<=1800,"Peer lifetime must be 30 to 1800 seconds");
    let service=qa_opt("--uuid","");hc_wire(service);sd_setup(service);
    let state=c_json("{\"ready\":false,\"connected\":false,\"bytes_received\":0,\"echoed\":false,\"closed\":false,\"error\":null}");
    qa_str(state,"uuid",service);hc_connect(state,seconds*1000);br_init(h_cat("Collie RFCOMM test peer ",qa_random(4)),0);hc_ready();
    while net_now()<hc_finish{
        let psm=br_event(250);if psm==1{sd_reply();}if psm==3{rf_packet(lc_payload,lc_length);}
        if rf_sent==32768 && !cj_int(state,"echoed"){qa_flag(state,"echoed",1);hc_save();}
    }
    return hc_close();
}
