// Virtual HID host for the disposable Android emulator. All report traffic
// stays in the test controller. No input is attached to the local desktop.
import "bluetooth/classic.flex";
import "bluetooth/sdp.flex";
global hd_command=0;
global hd_initiate=0;
global hd_ctrl=0;
global hd_intr=0;
global hd_unanswered=0;
fn hd_phase(value){qa_str(hc_state,"phase",value);hc_save();}
fn hd_pass(text){j_push(j_need(hc_state,"checks"),j_string(text));hc_save();}
fn br_on_open(psm){
    if psm==1{return 0;}
    hc_require(br_encrypted,"HID channel must be encrypted");
    let row=qa_num(qa_num(j_object(),"psm",psm),"handle",lc_handle);qa_flag(row,"encrypted",1);
    j_push(cj_array(hc_state,"channel_opens"),row);if br_ready(17) && br_ready(19){hc_add("connections");}hc_save();
}
fn br_on_close(psm){if psm==17 || psm==19{hc_add("closed_channels");hc_save();}}
fn hd_tick(end){
    if !hc_finish{hc_close();syscall(231,0,0,0,0,0,0);}
    hc_require(net_now()<end && net_now()<hc_finish,h_cat("Timed out in ",j_s(hc_state,"phase")));
    let psm=br_event(50);if psm==1{sd_reply();}
    if psm==17{
        if hd_unanswered{
            hc_require(lc_length && (load8(lc_payload)&240)!=160,"An unanswered HID operation returned a value");
            j_push(hd_unanswered,j_string(h_hex(lc_payload,lc_length)));
        }else{
            hc_require(!hd_ctrl,"Duplicate HID control reply");hd_ctrl=h_hex(lc_payload,lc_length);
        }
    }
    if psm==19{hc_require(!hd_intr,"Duplicate interrupt report");hd_intr=h_hex(lc_payload,lc_length);}
}
fn hd_count(key,n,ms){
    let end=net_now()+ms;while j_n(hc_state,key)<n{hd_tick(end);}
}
fn hd_control(req,expected){
    hc_require(!hd_ctrl,"Unexpected control reply");br_send(17,req);let end=net_now()+8000;
    while !hd_ctrl{hd_tick(end);}hc_require(h_equal(hd_ctrl,expected),"Wrong HID control response");hd_ctrl=0;
}
fn hd_bytes(factor,offset){
    let data=h_take(510);let i=0;while i<510{store8(data+i,i*factor+offset);i=i+1;}return h_hex(data,510);
}
fn hd_reports(){
    hd_phase("waiting_channels");hd_count("connections",1,120000);
    hd_pass("Paired Android device opens encrypted HID control and interrupt channels");
    hd_phase("get_report");hd_control("4301",h_cat("a301",hd_bytes(1,0)));
    hd_pass("GET_REPORT returns all 510 VM-owned bytes including zero and high-bit data");
    hd_control("4302","02");hd_pass("Invalid report ID returns handshake error 2");
    hd_phase("set_report");let value=hd_bytes(7,13);hd_control(h_cat("5201",value),"00");hd_control("4201",h_cat("a201",value));
    hd_pass("SET_REPORT is acknowledged and the VM returns the new 510-byte value");
    hd_phase("interrupt");value=hd_bytes(11,17);br_send(19,h_cat("a201",value));let until=net_now()+8000;
    while !hd_intr{hd_tick(until);}hc_require(h_equal(hd_intr,h_cat("a101",value)),"Wrong HID interrupt response");hd_intr=0;
    hd_control("4201",h_cat("a201",value));hd_pass("Interrupt output report returns through an independently verified input report");
    hd_phase("protocol");hd_control("70","00");hd_control("60","a000");hd_control("71","00");hd_control("60","a001");
    hd_pass("Boot and report protocols are exchanged and confirmed");
    hd_phase("disconnect_ready");hd_count("closed_channels",2,40000);hd_pass("VM disconnect closes both peer channels");
    hd_phase("waiting_reconnect");hd_count("connections",2,40000);hd_control("4201",h_cat("a201",value));
    hd_pass("Fresh HID connection serves the persisted report");hd_phase("unplug");br_send(17,"15");
    hd_count("closed_channels",4,40000);hd_pass("Virtual cable unplug closes both channels");
}
fn hd_marker(label){
    let end=net_now()+25000;
    while net_now()<end{
        if h_exists(hd_command){
            let mark=h_mark();let data=qa_load(hd_command);
            if qa_is(data,"phase",label){
                let time=j_dump(j_need(data,"at"));let dot=h_find(time,".");
                hc_require(dot>0 && h_len(time)==dot+4,"Invalid HID command timestamp");
                return h_number(h_slice(time,dot))*1000+h_number(time+dot+1);
            }
            h_reset(mark);
        }
        hd_tick(end);
    }
    return hc_fail(h_cat("Missing HID marker ",label));
}
fn hd_close_wait(label,n,ms,start){
    hd_count("closed_channels",n,ms);let elapsed=net_now()-start;
    qa_num(hc_state,h_cat(label,"_close_ms"),elapsed);j_set(hc_state,h_cat(label,"_responses"),hd_unanswered);
    hd_unanswered=0;hc_save();return elapsed;
}
fn hd_controls(){
    hd_phase("waiting_timeout_channels");hd_count("connections",1,120000);hd_unanswered=j_array();
    let began=net_now();br_send(17,"4301");hd_phase("timeout_request_sent");hd_close_wait("timeout",2,12000,began);
    hd_pass("Unanswered GET_REPORT closes both channels without serving data");hd_phase("waiting_overlap_channels");
    hd_count("connections",2,40000);hd_unanswered=j_array();br_send(17,"4301");hd_phase("overlap_first_sent");
    hd_marker("overlap_first_observed");began=net_now();br_send(17,"4301");hd_phase("overlap_second_sent");
    hd_close_wait("overlap",4,12000,began);hd_pass("Overlapping requests retire the peer without a stale report");
    hd_phase("waiting_fresh_channels");hd_count("connections",3,40000);hd_control("4301","a30173616665");
    hd_pass("A fresh request receives only its own response");hd_phase("fresh_report_received");hd_marker("fresh_survived");
    hd_count("closed_channels",6,40000);hd_pass("Old deadlines leave the fresh peer intact through explicit close");
}
fn hd_reconnect(label){
    hd_marker(h_cat(label,"_connect_requested"));let end=net_now()+22000;
    if lc_handle<0{br_connect(j_value(j_at(j_need(hc_state,"acl_peers"),0)));while lc_handle<0{hd_tick(end);}}
    br_secure();while !br_encrypted{hd_tick(end);}let psm=17;
    while psm<=19{
        if !br_ready(psm){
            br_request(psm);while !br_ready(psm){hd_tick(end);}
            let name="control";if psm==19{name="interrupt";}
            j_push(cj_array(hc_state,"peer_opened_channels"),qa_str(qa_str(j_object(),"stage",label),"channel",name));
        }
        psm=psm+2;
    }
    hc_save();
}
fn hd_lifecycle(){
    let stages=qa_words("radio collie_revoke runtime_revoke");let i=0;
    while i<3{
        let label=h_at(stages,i);hd_phase(h_cat3("waiting_",label,"_channels"));
        if i && hd_initiate{hd_reconnect(label);}
        let ms=40000;if !i{ms=120000;}hd_count("connections",i+1,ms);
        hd_unanswered=j_array();br_send(17,"4301");hd_phase(h_cat(label,"_request_sent"));
        let start=hd_marker(h_cat(label,"_started"));let wait=hd_close_wait(label,2*(i+1),20000,start);
        hc_require(wait>=0 && wait<=10000,"HID cleanup exceeded deadline");hd_pass(h_cat(label," closed both channels without returning stale data"));i=i+1;
    }
    hd_phase("waiting_fresh_channels");if hd_initiate{hd_reconnect("fresh");}
    hd_count("connections",4,40000);hd_control("4301","a30173616665");hd_pass("Fresh HID channels serve only their current report");
    hd_phase("fresh_report_received");hd_count("closed_channels",8,40000);
    hc_require(j_count(j_need(hc_state,"channel_opens"))==8 && !br_ready(17) && !br_ready(19),"Unclosed HID channels");
    qa_flag(hc_state,"all_opened_channels_closed",1);hd_pass("All eight encrypted channels closed");
}
fn main(argc,argv){
    if !hc_args(argc,argv){h_assert(h_len(hd_bytes(11,17))==1020 && h_starts(hd_bytes(1,0),"000102"),"Report oracle");return hc_check();}
    let mode=qa_opt("--scenario","reports");let reports=h_equal(mode,"reports");let controls=h_equal(mode,"controls");
    h_assert(reports || controls || h_equal(mode,"lifecycle"),"Invalid HID scenario");hd_command=qa_opt("--command",0);
    h_assert(reports || h_len(hd_command),"Pass --command for lifecycle and controls");
    br_security=qa_arg("--secure-reconnect");hd_initiate=qa_arg("--host-reconnect");
    h_assert(!br_security || !hd_initiate,"Select one reconnect policy");
    let state=c_json("{\"ready\":false,\"error\":null,\"checks\":[],\"phase\":\"starting\",\"connections\":0,\"closed_channels\":0,\"done\":false}");
    qa_flag(state,"peer_requests_reconnect_security",br_security!=0);qa_flag(state,"peer_initiates_reconnect",hd_initiate!=0);
    if !reports && !controls{j_set(state,"hci_trace",j_array());}
    hc_connect(state,300000);br_init(h_cat("Collie HID test peer ",qa_random(4)),1);hc_ready();
    if reports{hd_reports();}else if controls{hd_controls();}else{hd_lifecycle();}
    qa_flag(state,"done",1);hd_phase("done");hc_finish=net_now()+120000;
    while net_now()<hc_finish{let psm=br_event(200);if psm==1{sd_reply();}}
    return hc_close();
}
