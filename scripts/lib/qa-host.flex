// Client for the actual desktop service's newline-delimited protocol.
// A single driver owns one service and one temporary data directory at a time.
import "qa.flex";
global qh_proc=0;
global qh_data=0;
global qh_view=0;
global qh_packets=0;
global qh_notices=0;
global qh_pos=0;
global qh_deadline=0;
global qh_views=0;

fn qh_packet(packet){
    j_push(qh_packets,packet);
    if qh_views{
        let session=j_s(packet,"chat_session");qh_view=j_get(qh_views,session);
        if !qh_view{qh_view=j_object();j_set(qh_views,session,qh_view);}
    }
    let kind=cj_text(packet,"action");
    if h_equal(kind,"clear"){
        if qh_views{j_set(qh_view,"cards",j_array());}else{qh_view=c_json("{\"cards\":[]}");}
    }
    if h_equal(kind,"update") || h_equal(kind,"restore"){qa_merge(qh_view,cj_get(packet,"data"));}
    if h_equal(kind,"append"){
        let dst=cj_array(qh_view,"cards");let src=j_need(packet,"append_cards");let i=0;
        while i<j_count(src){j_push(dst,j_at(src,i));i=i+1;}
    }
    if h_equal(kind,"notice"){j_push(qh_notices,j_string(cj_text(packet,"text")));}
}
fn qh_read(){
    let raw=h_out(qh_proc);let end=h_size(load64(qh_proc+16));let i=qh_pos;let count=0;
    while i<end{
        if load8(raw+i)==10{
            if i>qh_pos{qh_packet(c_json(h_slice(raw+qh_pos,i-qh_pos)));count=count+1;}
            qh_pos=i+1;
        }
        i=i+1;
    }
    return count;
}
fn qh_limit(ms){qh_deadline=net_now()+ms;}
fn qh_poll(){
    if h_pump(qh_proc,10){h_die("Desktop service closed while waiting for a response");}
    h_assert(net_now()<qh_deadline,"Desktop service did not send the expected update");
    return qh_read();
}
fn qh_open(data,options){
    qh_data=data;qh_view=j_object();qh_packets=j_array();qh_notices=j_array();qh_pos=0;
    let args=h_args(qa_bin("service-native"),"--app",h_absolute("desktop"),"--data",data,0);
    qa_append(args,options);qh_proc=h_spawn(args,0,0);qh_limit(15000);
    if qh_views{while !cj_int(qh_view,"total"){qh_poll();}return 0;}
    while !j_get(qh_view,"session_id") || !j_get(qh_view,"workers"){qh_poll();}
}
fn qh_command(kind){return qa_str(j_object(),"kind",kind);}
fn qh_send(row){qa_send(qh_proc,row);qh_limit(15000);}
fn qh_text(kind,key,text){qh_send(qa_str(qh_command(kind),key,text));}
fn qh_root(){return h_join(h_join(qh_data,"sessions"),j_s(qh_view,"session_id"));}
fn qh_saved(){return qa_load(h_join(qh_root(),"session.json"));}
fn qh_close(){
    qa_eof(qh_proc);h_check(qa_wait(qh_proc,7000),0,0);qh_read();qh_proc=0;
}

fn qh_start(name,fixture,options){
    let dir=qa_dir(name);let data=h_join(dir,"data");let args=h_vec();
    if fixture{
        let path=h_join(dir,"fixture.json");j_save(path,fixture);qa_pair(args,"--fixture",path);
    }else{
        let home=h_getenv("HOME");h_assert(home && h_starts(home,h_cat(qa_work,"/")),"Real login discovery requires an isolated home");
    }
    if options{qa_append(args,options);}qh_open(data,args);
}
fn qh_test(name,fixture){qh_start(name,fixture,0);}
fn qh_field(key){return cj_get(qh_view,key);}
fn qh_active(key){return qa_present(qh_field(key));}
fn qh_busy(){return cj_int(qh_view,"busy");}
fn qh_idle(){while qh_busy(){qh_poll();}}
fn qh_action(kind){qh_send(qh_command(kind));}
fn qh_num(kind,key,value){qh_send(qa_num(qh_command(kind),key,value));}
fn qh_wait_text(key,text){while !qa_is(qh_view,key,text){qh_poll();}}
fn qh_wait_int(key,n){while cj_int(qh_view,key)!=n{qh_poll();}}
fn qh_wait_len(key,n){while !qh_field(key) || j_count(qh_field(key))!=n{qh_poll();}}
fn qh_round(command){
    // A very fast turn can start and finish in the same read.
    let index=j_count(qh_packets);qh_send(command);let began=0;
    while !began{
        qh_poll();while index<j_count(qh_packets){
            if cj_int(cj_get(j_at(qh_packets,index),"data"),"busy"){began=1;}
            index=index+1;
        }
    }
    qh_idle();
}
fn qh_submit(text){qh_round(qa_str(qh_command("submit"),"text",text));}
fn qh_permission(key,allowed){
    qh_send(qa_flag(qa_str(qh_command("permission"),"key",key),"allowed",allowed));
    while !qa_same(cj_get(qh_field("policy"),key),j_bool(allowed)){qh_poll();}
}
fn qh_request(key){
    while !qa_is(qh_field("permission_request"),"key",key){qh_poll();}
    return qh_field("permission_request");
}
fn qh_decide(request,allowed,stop){
    let cmd=qh_command("permission_decision");j_set(cmd,"request_id",j_need(request,"request_id"));qa_flag(cmd,"allowed",allowed);qa_flag(cmd,"stop",stop);qh_send(cmd);
}
fn qh_quiet(){if j_count(qh_notices){h_die(h_cat("Unexpected service notice ",j_dump(qh_notices)));}}
fn qh_result(){
    let result=qa_find(j_need(qh_saved(),"cards"),"kind","result");h_assert(result,"No saved VM result");
    return j_need(result,"observation");
}
fn qh_navigation(nav){qh_send(j_set(qh_command("navigation"),"data",nav));}
fn qh_wait_notice(){while !j_count(qh_notices){qh_poll();}return j_value(qa_last(qh_notices));}
fn qh_drain(ms){let end=net_now()+ms;qh_limit(ms+1000);while net_now()<end{qh_poll();}}
fn qh_response(){let n=j_count(qh_packets);while j_count(qh_packets)==n{qh_poll();}}
fn qh_ui_notice(part){h_assert(h_has(qh_wait_notice(),part),"Unexpected service error");}
fn qh_login_state(status){while !qa_is(qh_field("account_login"),"status",status){qh_poll();}}
fn qh_card(kind){return qa_find(qh_field("cards"),"kind",kind);}
fn qh_message(text){return qa_done_usage(qa_message(text));}
fn qh_tool(src,id){return qa_done_usage(qa_tool(src,id));}
fn qh_lag(text,n){
    let events=qa_one(qa_str(qa_str(j_object(),"type","response.output_text.delta"),"delta",text));let i=0;
    while i<n{j_push(events,qa_str(j_object(),"type","response.created"));i=i+1;}
    j_push(events,qh_message("Finished"));return qa_one(j_set(j_object(),"events",events));
}
