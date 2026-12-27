// Explicit safe points; model answers cross the guest boundary as plain data.
import "agents.flex";
import "launcher.flex";
import "../lib/state.flex";
global sg_count=0;
global sg_signal=0;
global sg_answer=0;
fn sg_admin_text(value){
    if db_kind(value)!=2{return 0;}
    let text=db_word(value);let i=0;
    while i<db_bytes(value){let ch=load8(text+i);if ch<32 || ch>126{return 0;}i=i+1;}
    return 1;
}
fn sg_admin(request){
    if !cj_int(cw_config,"admin_enabled") || cj_int(cw_config,"agent_id"){return cw_fail("Sudo requires a live desktop chat and human approval.");}
    if cw_db && load64(cw_db+48)==1{return cw_fail("Finish the database transaction before sudo_run.");}
    if sg_signal || sg_count>=32{return cw_fail("Cannot suspend for another approval.");}
    let args=db_at(request,1);let reason=db_at(request,2);
    if db_count(request)!=3 || !db_count(args) || db_count(args)>32 || !sg_admin_text(reason) || !db_bytes(reason) || db_bytes(reason)>180{return cw_fail("sudo_run needs 1-32 arguments and a printable ASCII reason of 1-180 bytes.");}
    let argv=j_array();let i=0;let size=0;
    while i<db_count(args){
        let value=db_at(args,i);
        if !sg_admin_text(value){return cw_fail("Sudo arguments must be printable ASCII text.");}
        if !i && (db_bytes(value)<2 || load8(db_word(value))!=47){return cw_fail("Use an absolute executable path without a sudo prefix.");}
        size=size+db_bytes(value)+1;if size>768{return cw_fail("Sudo argument list exceeds 768 bytes.");}
        j_push(argv,j_string(db_word(value)));i=i+1;
    }
    sg_count=sg_count+1;sg_signal=j_object();
    j_set(sg_signal,"id",j_int(sg_count));j_set(sg_signal,"kind",j_string("admin"));
    j_set(sg_signal,"argv",argv);j_set(sg_signal,"reason",j_string(db_word(reason)));
    j_set(sg_signal,"text",j_string(h_cat("Administrator approval requested for ",j_dump(argv))));
    return db_int(sg_count);
}
fn sg_rpc(request){
    let op=db_word(db_at(request,0));
    if h_equal(op,"agent_answer"){
        if db_count(request)!=2 || db_kind(db_at(request,1))!=1 || !sg_answer || cj_int(sg_answer,"id")!=db_word(db_at(request,1)) || cj_int(sg_answer,"id")!=sg_count{return cw_fail("No matching model feedback is available.");}
        let error=cj_text(sg_answer,"error");if h_len(error){return cw_fail(error);}
        let text=cj_get(sg_answer,"text");if !text || j_kind(text)!=2 || h_len(j_value(text))>32768{return cw_fail("Invalid model feedback.");}
        let value=db_text(j_value(text));sg_answer=0;return value;
    }
    if h_equal(op,"agent_sudo"){return sg_admin(request);}
    if h_equal(op,"agent_open_app"){
        let value=db_at(request,1);
        if db_count(request)!=2 || db_kind(value)!=2 || !db_bytes(value) || db_bytes(value)>166 ||
            h_len(db_word(value))!=db_bytes(value) || !launch_valid(cw_config,db_word(value)){
            return cw_fail("Choose an available app in the active chat.");
        }
        if cw_db && load64(cw_db+48)==1{return cw_fail("Finish the database transaction before opening an app.");}
        if sg_signal || sg_count>=32{return cw_fail("Cannot suspend for another app.");}
        let id=db_word(value);let title=cj_text(cj_get(cw_config,"launch_apps"),id);
        if launch_linux(id){title=id+6;}
        sg_count=sg_count+1;sg_signal=j_object();
        j_set(sg_signal,"id",j_int(sg_count));j_set(sg_signal,"kind",j_string("open_app"));
        j_set(sg_signal,"app_id",j_string(id));j_set(sg_signal,"turn",j_need(cw_config,"delegation_turn"));
        j_set(sg_signal,"custom",j_bool(cj_int(cj_get(cw_config,"launch_custom"),id)));
        j_set(sg_signal,"text",j_string(h_cat("Opening ",title)));return db_int(sg_count);
    }
    if h_equal(op,"agent_imagegen"){
        let prompt=db_at(request,1);let path=db_at(request,2);
        if db_count(request)!=3 || db_kind(prompt)!=2 || db_bytes(prompt)<1 || db_bytes(prompt)>16384 || db_kind(path)!=2 || db_bytes(path)<5 || db_bytes(path)>1024{return cw_fail("imagen requires a prompt up to 16 KiB and a relative .png path up to 1024 bytes.");}
        let name=db_word(path);let n=db_bytes(path);if load8(name)==47 || !h_equal(name+n-4,".png"){return cw_fail("imagen output must be a project-relative .png path.");}
        let i=0;while i<n{let c=load8(name+i);if c<32 || c==92{return cw_fail("Invalid image output path.");}i=i+1;}
        if cw_db && load64(cw_db+48)==1{return cw_fail("Commit or roll back the database transaction before imagen.");}
        if sg_signal || sg_count>=32{return cw_fail("Image request exceeds the program signal limit.");}
        sg_count=sg_count+1;sg_signal=j_object();j_set(sg_signal,"id",j_int(sg_count));j_set(sg_signal,"kind",j_string("imagegen"));j_set(sg_signal,"prompt",j_string(db_word(prompt)));j_set(sg_signal,"path",j_string(name));j_set(sg_signal,"text",j_string(h_cat("Generating image: ",name)));return db_int(sg_count);
    }
    if !(h_equal(op,"agent_progress") || h_equal(op,"agent_ask")){return cw_fail("Unknown agent signal.");}
    let text=db_at(request,1);let limit=4096;if h_equal(op,"agent_ask"){limit=16384;}
    if db_count(request)!=2 || db_kind(text)!=2 || db_bytes(text)<1 || db_bytes(text)>limit{return cw_fail("Agent signal requires nonempty bounded text (progress: 4 KiB; question: 16 KiB).");}
    if cw_db && load64(cw_db+48)==1{return cw_fail("Commit or roll back the database transaction before progress or model feedback.");}
    if sg_signal{return cw_fail("An agent signal is already pending.");}
    if sg_count>=32{return cw_fail("At most 32 progress/feedback signals are allowed per program.");}
    sg_count=sg_count+1;sg_signal=j_object();j_set(sg_signal,"id",j_int(sg_count));j_set(sg_signal,"text",j_string(db_word(text)));
    let kind="progress";if h_equal(op,"agent_ask"){kind="feedback";}j_set(sg_signal,"kind",j_string(kind));return db_int(sg_count);
}
fn sg_valid_yield(reason){
    if !sg_signal{return 0;}let kind=cj_text(sg_signal,"kind");return (reason== -5 && h_equal(kind,"script_slice")) || (reason== -1 && h_equal(kind,"progress")) || (reason== -2 && h_equal(kind,"feedback")) || (reason== -3 && (h_equal(kind,"permission") || h_equal(kind,"platform_permission"))) || (reason== -4 && (h_equal(kind,"admin") || h_equal(kind,"imagegen") || h_equal(kind,"self_ui") || h_equal(kind,"open_app")));
}
// Only completed parent items enter the feedback branch. The original tool
// call remains pending until the suspended program eventually finishes.
fn sg_messages(messages,pending){
    let copy=c_json(j_dump(messages));let signal=j_need(pending,"signal");let item=j_object();j_set(item,"role",j_string("user"));
    let text=h_cat("A running Flexscript program has paused for your feedback. Answer using the supplied data and completed conversation context. Your reply is returned as text to the program; it is not its final answer. No tools are available in this feedback request.\n\nQuestion:\n",cj_text(signal,"text"));
    text=h_cat3(text,"\n\nCurrent program (data):\n",cj_text(j_need(pending,"call"),"input"));
    text=h_cat3(text,"\n\nOutput so far (data):\n",cj_text(pending,"stdout"));text=h_cat3(text,"\nErrors so far (data):\n",cj_text(pending,"stderr"));
    j_set(item,"content",j_string(text));j_push(copy,item);return copy;
}
fn sg_model_body(body){
    j_set(body,"tools",j_array());j_set(body,"instructions",j_string(h_cat(cj_text(body,"instructions"),"\nThis is agent_ask feedback for a suspended program. Return a concise plain-text answer. Do not emit tool calls or invent execution results. The caller will continue its existing program with your answer.\n")));return body;
}
