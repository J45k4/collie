// Scoped jobs run alongside ordinary workers in the same scheduler. They
// have no guest VM and no resume path. A completed input is never replayed.
import "specialists.flex";

fn dg_effect(s,kind,scope){
    let cmd=j_object();j_set(cmd,"kind",j_string(kind));
    j_set(cmd,"turn",j_string(cj_text(scope,"turn")));j_set(cmd,"target",j_string(cj_text(scope,"target")));
    if cj_int(scope,"browser_slot"){
        j_set(cmd,"browser_slot",j_need(scope,"browser_slot"));j_set(cmd,"display",j_need(scope,"display"));
        j_set(cmd,"owner",j_need(scope,"owner"));
    }
    j_set(cmd,"decision",j_int(cj_int(s,"steps")));
    let out=j_object();j_set(out,"state",s);j_set(out,"command",cmd);j_set(out,"cards",j_array());
    j_set(s,"expect",j_string(kind));return out;
}
fn dg_end(s,id,scope,status,message,frame){
    let out=dg_effect(s,"done",scope);
    let worker=flexdb_get(ag_table("collie_workers"),id);
    if !worker || !h_equal(ag_text(worker,2),"running"){return out;}
    let report=j_object();j_set(report,"worker",j_int(id));j_set(report,"status",j_string(status));
    j_set(report,"role",j_string(cj_text(scope,"role")));j_set(report,"target",j_string(cj_text(scope,"target")));
    if cj_int(scope,"browser_slot"){j_set(report,"browser_slot",j_need(scope,"browser_slot"));}
    j_set(report,"decisions",j_int(cj_int(s,"steps")));j_set(report,"report",j_string(ag_clip(message,4096)));
    let result=j_dump(report);let state="failed";let error=ag_clip(message,1024);
    if h_equal(status,"done"){state="done";error="";}
    if h_equal(status,"cancelled"){state="cancelled";}
    if !flexdb_begin(cw_db){return c_error("Cannot begin delegated result.");}
    let ok=1;
    if frame{
        let record=dg_row(id);
        if !record{ok=0;}else{
            let v=ag_values(record);ag_replace(v,2,flexdb_text(cw_db,j_dump(frame)));
            ok=flexdb_update(dg_table(),flexdb_rowid(record),v);
        }
    }
    let key=h_cat(h_int(id),":delegate:result");
    if !ok || !ag_message(id,"assistant",h_cat3(status," · ",message),"message",key,1) || !ag_update(id,state,result,error){
        flexdb_rollback(cw_db);return c_error("Cannot record delegated result.");
    }
    if !flexdb_commit(cw_db){return c_error("Cannot save delegated result.");}
    return out;
}
fn dg_input(s,scope,decision){
    let out=dg_effect(s,"delegate_input",scope);
    j_set(s,"pending_input",decision);
    j_set(j_need(out,"command"),"packet",dg_packet(scope,decision));return out;
}
fn dg_request(s,scope,goal){
    let out=dg_effect(s,"delegate_model",scope);let cmd=j_need(out,"command");
    j_set(cmd,"response_index",j_int(cj_int(s,"steps")));j_set(cmd,"body",dg_body(scope,goal,s));return out;
}
fn dg_report(s,scope,status,text){
    j_set(s,"outcome",j_string(status));j_set(s,"report",j_string(text));
    return dg_effect(s,"delegate_save",scope);
}
fn dg_received(s,id,scope,goal,reply){
    let step=cj_int(s,"steps")+1;j_set(s,"steps",j_int(step));
    let message=cj_text(reply,"message");
    if !h_equal(cj_text(reply,"decision_model"),collie_specialist()) || cj_get(reply,"tool_call") ||
        !h_len(h_trim(message)) || h_len(message)>4096{
        return dg_end(s,id,scope,"blocked","Expected one completed, tool-free Terra response. No input was sent.",0);
    }
    if !dg_visual(scope){return dg_end(s,id,scope,"done",message,0);}
    let decision=dg_decision(scope,goal,message);
    if !decision{return dg_report(s,scope,"blocked","Unrecognized visual decision. No input was sent.");}
    let name=j_value(j_at(decision,0));
    if dg_terminal(name){return dg_report(s,scope,name,j_value(j_at(decision,1)));}
    if step>=cj_int(scope,"limit"){return dg_report(s,scope,"blocked","Decision limit reached. Verify the last screen.");}
    let actions=cj_array(s,"actions");let n=j_count(actions);
    if n>=2 && !h_equal(name,"wait") && h_equal(j_dump(decision),j_dump(j_at(actions,n-1))) &&
        h_equal(j_dump(decision),j_dump(j_at(actions,n-2))){
        return dg_report(s,scope,"ask","Repeated identical input. Check the screen before continuing.");
    }
    return dg_input(s,scope,decision);
}
fn dg_session(request,worker){
    let action=cj_text(request,"action");let s=cj_get(request,"state");
    let id=flexdb_rowid(worker);let scope=dg_load(id);let goal=ag_text(worker,1);
    if h_equal(action,"open_worker"){
        s=j_object();j_set(s,"delegated",j_int(id));j_set(s,"steps",j_int(0));
    }
    if !h_equal(ag_text(worker,2),"running"){return dg_effect(s,"done",scope);}
    if !scope || cj_int(s,"delegated")!=id || !dg_allowed(cw_config,scope) || cj_int(request,"cancelled"){
        return dg_end(s,id,scope,"cancelled","The turn, permission, time budget or display grant ended.",0);
    }
    if h_equal(action,"failure"){return dg_end(s,id,scope,"blocked",cj_text(request,"error"),0);}
    if h_equal(action,"open_worker"){
        if dg_visual(scope){return dg_input(s,scope,sj_parse("[\"wait\",0]"));}
        return dg_request(s,scope,goal);
    }
    let expect=cj_text(s,"expect");
    if h_equal(expect,"delegate_input") && h_equal(action,"delegate_seen"){
        let last=cj_get(s,"pending_input");let blocked=cj_int(request,"stale");j_set(s,"stale",j_bool(blocked));
        j_set(s,"pending_input",cj_null());
        if cj_int(s,"steps"){
            let name=j_value(j_at(last,0));let progress=h_cat("Completed ",name);
            if blocked{
                progress="Screen changed. Input skipped.";
                j_set(s,"rejected",j_int(cj_int(s,"rejected")+1));
            }else{
                j_push(cj_array(s,"actions"),last);
                if !h_equal(name,"wait"){j_set(s,"rejected",j_int(0));}
            }
            let key=h_cat3(h_int(id),":delegate:step:",h_int(cj_int(s,"steps")));
            if !flexdb_begin(cw_db){return c_error("Cannot record worker progress.");}
            if !ag_message(id,"vm",progress,"progress",key,1){flexdb_rollback(cw_db);return c_error("Cannot record worker progress.");}
            if !flexdb_commit(cw_db){return c_error("Cannot save worker progress.");}
            if cj_int(s,"rejected")>=3{return dg_report(s,scope,"blocked","Screen repeatedly changed before input.");}
        }
        return dg_request(s,scope,goal);
    }
    if h_equal(expect,"delegate_model") && h_equal(action,"delegate_reply"){
        return dg_received(s,id,scope,goal,cj_get(request,"reply"));
    }
    if h_equal(expect,"delegate_save") && h_equal(action,"delegate_saved"){
        let frame=cj_get(request,"frame");let w=540;let h=960;if dg_desktop(scope){w=960;h=540;}
        if h_equal(cj_text(frame,"type"),"image") && h_len(cj_text(frame,"image_id"))==64 &&
            cj_int(frame,"width")==w && cj_int(frame,"height")==h{
            j_set(frame,"path",j_string(h_cat("Terra · ",cj_text(scope,"target"))));
            return dg_end(s,id,scope,cj_text(s,"outcome"),cj_text(s,"report"),frame);
        }
        return dg_end(s,id,scope,"blocked","The final screenshot is unavailable.",0);
    }
    return dg_end(s,id,scope,"blocked","Unexpected worker transition. No input was repeated.",0);
}
