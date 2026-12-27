import "../lib/state.flex";
import "../flexscript/lib/net/civil-time.flex";
import "../lib/safe-json.flex";

global co_tz_offset=0;
global co_has_tz_offset=0;
global co_last_limit=0;
global co_last_reset=0;
global oc_last_rejected=0;

// Platform transports execute this descriptor; backend identity, auth
// headers and timeouts are provider policy shared with the conversation core.
fn co_http_transport(auth){
    let out=j_object();j_set(out,"url",j_string("https://chatgpt.com/backend-api/codex/responses"));j_set(out,"method",j_string("POST"));
    let headers=j_object();j_set(headers,"Authorization",j_string(h_cat("Bearer ",j_s(auth,"access"))));j_set(headers,"ChatGPT-Account-ID",j_need(auth,"account"));j_set(headers,"originator",j_string("collie"));j_set(headers,"User-Agent",j_string("collie/0.1"));j_set(headers,"Content-Type",j_string("application/json"));j_set(headers,"Accept",j_string("text/event-stream"));j_set(headers,"Accept-Encoding",j_string("identity"));j_set(out,"headers",headers);
    j_set(out,"connect_timeout_ms",j_int(30000));j_set(out,"read_timeout_ms",j_int(120000));return out;
}
fn co_transport(auth){
    let out=co_http_transport(auth);let headers=j_need(out,"headers");let upgrade=j_object();
    j_set(upgrade,"Authorization",j_need(headers,"Authorization"));
    j_set(upgrade,"ChatGPT-Account-ID",j_need(headers,"ChatGPT-Account-ID"));
    j_set(upgrade,"originator",j_need(headers,"originator"));
    j_set(upgrade,"User-Agent",j_need(headers,"User-Agent"));
    j_set(upgrade,"Accept-Encoding",j_string("identity"));
    j_set(upgrade,"OpenAI-Beta",j_string("responses_websockets=2026-02-06"));
    j_set(out,"websocket_url",j_string("wss://chatgpt.com/backend-api/codex/responses"));
    j_set(out,"websocket_headers",upgrade);
    return out;
}
fn co_http_status(status) {
    if status==401 {return "ChatGPT login rejected. Let Codex refresh auth.json or run codex login.";}
    if status==429 {return "Codex usage limit reached; retry later.";}
    return h_cat3("Codex backend returned HTTP ",h_int(status),".");
}
fn co_set_tz(offset){
    if offset>=-50400 && offset<=50400{co_tz_offset=offset;co_has_tz_offset=1;}
    else{co_tz_offset=0;co_has_tz_offset=0;}
    return 0;
}
fn co_err_now(){
    let ts=h_take(16);
    if syscall(228,0,ts,0,0,0,0)!=0{return 0;}
    return load64(ts);
}
fn co_err_num(o,key){
    let v=cj_get(o,key);if !v{return 0;}
    if j_kind(v)==1{let n=j_value(v);if n>0{return n;}return 0;}
    if j_kind(v)==6{
        let raw=j_value(v);let i=0;let n=0;
        while i<12{
            let c=load8(raw+i);
            if c<48 || c>57{
                if i>0 && n>0 && (c==0 || c==46){return n;}
                return 0;
            }
            n=n*10+(c-48);i=i+1;
        }
        let end=load8(raw+i);
        if n>0 && (end==0 || end==46){return n;}
    }
    return 0;
}
fn co_clean_error(text){
    if !text || !h_len(text){return "";}
    let out=h_buffer();let i=0;let space=0;let trunc=0;
    while load8(text+i) && !trunc{
        let c=load8(text+i);
        if c==9 || c==10 || c==13 || c==32{if h_size(out){space=1;}}
        else if c>=33 && c!=127{
            if (c&192)!=128 && h_size(out)>=280{trunc=1;}
            else{
                if space{h_text(out," ");space=0;}
                h_append(out,text+i,1);
            }
        }
        i=i+1;
    }
    if trunc{h_text(out,"...");}
    let res=h_data(out);
    if h_has(res,"Bearer "){return "";}
    return res;
}
fn co_code_in(a,b,list){
    if h_len(a) && !h_has(a,"|") && h_has(list,h_cat3("|",a,"|")){return 1;}
    if h_len(b) && !h_has(b,"|") && h_has(list,h_cat3("|",b,"|")){return 1;}
    return 0;
}
fn co_format_reset(resets_at,now){
    if resets_at<=0 || resets_at>253402300799{return "";}
    let target=resets_at;let ref=now;let utc=!co_has_tz_offset;
    if co_has_tz_offset{target=target+co_tz_offset;if ref>0{ref=ref+co_tz_offset;}}
    if target<0 || target>253402300799{return "";}
    let tm=h_take(40);if !ct_gmtime(target,tm,40){return "";}
    let min=load64(tm+4)&0xffffffff;let hour=load64(tm+8)&0xffffffff;
    let day=load64(tm+12)&0xffffffff;let mon=load64(tm+16)&0xffffffff;
    let year=(load64(tm+20)&0xffffffff)+1900;
    let ampm="AM";let h12=hour;
    if h12>=12{ampm="PM";if h12>12{h12=h12-12;}}
    if !h12{h12=12;}
    let mm=h_int(min);if min<10{mm=h_cat("0",mm);}
    let clock=h_cat3(h_int(h12),":",h_cat3(mm," ",ampm));
    let same=0;
    if ref>0 && ref<=253402300799{
        let nt=h_take(40);
        if ct_gmtime(ref,nt,40){
            same=(load64(nt+12)&0xffffffff)==day && (load64(nt+16)&0xffffffff)==mon && (load64(nt+20)&0xffffffff)+1900==year;
        }
    }
    if !same{
        let mname=h_slice("JanFebMarAprMayJunJulAugSepOctNovDec"+mon*3,3);
        let suf="th";let mod100=day%100;
        if mod100<11 || mod100>13{
            let mod10=day%10;
            if mod10==1{suf="st";}else if mod10==2{suf="nd";}else if mod10==3{suf="rd";}
        }
        clock=h_cat3(h_cat3(mname," ",h_cat(h_int(day),suf)),h_cat3(", ",h_int(year)," "),clock);
    }
    if utc{clock=h_cat(clock," UTC");}
    return clock;
}
fn co_error_object(payload){
    if !payload || j_kind(payload)!=4{return 0;}
    let resp=cj_get(payload,"response");
    if resp && j_kind(resp)==4{
        let re=cj_get(resp,"error");
        if re && j_kind(re)!=0{return re;}
    }
    let err=cj_get(payload,"error");
    if err && j_kind(err)!=0{return err;}
    let detail=cj_get(payload,"detail");
    if detail && j_kind(detail)==4{
        let inner=cj_get(detail,"error");
        if inner && j_kind(inner)==4{return inner;}
        return detail;
    }
    return 0;
}
fn co_is_context_exceeded(payload){
    let err=co_error_object(payload);
    return h_equal(cj_text(err,"code"),"context_length_exceeded") ||
           h_equal(cj_text(err,"type"),"context_length_exceeded") ||
           h_equal(cj_text(payload,"code"),"context_length_exceeded") ||
           h_equal(cj_text(payload,"type"),"context_length_exceeded");
}
fn co_error_message(status,payload,now){
    co_last_limit=0;co_last_reset=0;
    let err=co_error_object(payload);
    let ptype=cj_text(payload,"type");
    let code=cj_text(err,"code");if !h_len(code){code=cj_text(payload,"code");}
    let etype=cj_text(err,"type");
    if !h_len(etype) && h_len(ptype) && !h_equal(ptype,"error") && !h_starts(ptype,"response."){etype=ptype;}
    let eff=status;if !eff{eff=cj_int(payload,"status");}if !eff{eff=cj_int(err,"status");}
    let msg="";
    if err && j_kind(err)==2{msg=co_clean_error(j_value(err));}
    if !h_len(msg){msg=co_clean_error(cj_text(err,"message"));}
    if !h_len(msg){msg=co_clean_error(cj_text(payload,"message"));}
    if !h_len(msg){msg=co_clean_error(cj_text(payload,"detail"));}
    let plan=cj_text(err,"plan_type");if !h_len(plan){plan=cj_text(payload,"plan_type");}
    let resets_at=co_err_num(err,"resets_at");if resets_at<=0{resets_at=co_err_num(payload,"resets_at");}
    let resets_in=co_err_num(err,"resets_in_seconds");if resets_in<=0{resets_in=co_err_num(payload,"resets_in_seconds");}
    if resets_at<=0 && resets_in>0 && now>0{resets_at=now+resets_in;}
    if co_is_context_exceeded(payload){return "Model context length exceeded.";}
    if eff==401 || co_code_in(code,etype,"|token_expired|invalid_api_key|unauthorized|authentication_error|"){return co_http_status(401);}
    if co_code_in(code,etype,"|usage_not_included|"){co_last_limit=1;if now>0{co_last_reset=now+86400;}return "Codex usage is not included in your current plan. Visit https://chatgpt.com/settings/usage for details.";}
    let is_usage=co_code_in(code,etype,"|usage_limit_reached|usage_limit_exceeded|insufficient_quota|quota_exceeded|spend_control_reached|api_spend_limit_exceeded|workspace_member_credits_depleted|workspace_owner_usage_limit_reached|workspace_member_usage_limit_reached|");
    let is_rate=eff==429 || co_code_in(code,etype,"|rate_limit_exceeded|rate_limit_reached|");
    if is_usage || is_rate{
        co_last_limit=1;if resets_at>0{co_last_reset=resets_at;}
        let reset=co_format_reset(resets_at,now);
        if is_usage || h_len(reset) || h_len(plan){
            let base="You've hit your usage limit. Visit https://chatgpt.com/settings/usage to purchase more credits";
            if co_code_in(plan,"","|team|business|enterprise|edu|") || co_code_in(code,etype,"|workspace_member_usage_limit_reached|workspace_member_credits_depleted|"){
                base="You've hit your usage limit. To get more access now, send a request to your admin";
            }else if h_equal(plan,"plus"){
                base="You've hit your usage limit. Upgrade to Pro (https://chatgpt.com/explore/pro), visit https://chatgpt.com/settings/usage to purchase more credits";
            }
            if h_len(reset){return h_cat3(base," or try again at ",h_cat(reset,"."));}
            return h_cat(base," or try again later.");
        }
        if h_len(msg){return h_cat("Codex usage limit reached: ",msg);}
        return co_http_status(429);
    }
    if h_equal(ptype,"response.incomplete"){
        let reason=co_clean_error(cj_text(cj_get(cj_get(payload,"response"),"incomplete_details"),"reason"));
        if h_len(reason){return h_cat3("Model response was incomplete (",reason,").");}
    }
    if h_len(msg){
        if eff>0{return h_cat3("Codex error (HTTP ",h_int(eff),h_cat("): ",msg));}
        return msg;
    }
    if eff>0{return co_http_status(eff);}
    if h_equal(ptype,"response.cancelled"){return "Model response was cancelled.";}
    return "Model response failed or was incomplete.";
}
fn co_http_error(status,body){
    if status==401{return co_http_status(401);}
    let parsed=0;
    if body && h_len(body){parsed=sj_parse(body);}
    return co_error_message(status,parsed,co_err_now());
}
fn oc_error_message(status,payload,now){
    co_last_limit=0;co_last_reset=0;oc_last_rejected=0;
    let err=co_error_object(payload);
    let ptype=cj_text(payload,"type");
    let code=cj_text(err,"code");if !h_len(code){code=cj_text(payload,"code");}
    let etype=cj_text(err,"type");
    if !h_len(etype) && h_len(ptype) && !h_equal(ptype,"error") && !h_starts(ptype,"response."){etype=ptype;}
    let eff=status;if !eff{eff=cj_int(payload,"status");}if !eff{eff=cj_int(err,"status");}
    let msg="";
    if err && j_kind(err)==2{msg=co_clean_error(j_value(err));}
    if !h_len(msg){msg=co_clean_error(cj_text(err,"message"));}
    if !h_len(msg){msg=co_clean_error(cj_text(payload,"message"));}
    if !h_len(msg){msg=co_clean_error(cj_text(payload,"detail"));}
    let resets_at=co_err_num(err,"resets_at");if resets_at<=0{resets_at=co_err_num(payload,"resets_at");}
    let resets_in=co_err_num(err,"resets_in_seconds");if resets_in<=0{resets_in=co_err_num(payload,"resets_in_seconds");}
    if resets_at<=0 && resets_in>0 && now>0{resets_at=now+resets_in;}
    if co_is_context_exceeded(payload){return "Model context length exceeded.";}
    if eff==401 || eff==403 || co_code_in(code,etype,"|token_expired|api_key_expired|invalid_api_key|unauthorized|authentication_error|permission_denied|"){
        oc_last_rejected=1;
        if h_len(msg){return h_cat("OpenCode Go API key was rejected: ",msg);}
        return "OpenCode Go API key was rejected. Check your OpenCode Go subscription or credentials.";
    }
    if eff==429 || co_code_in(code,etype,"|usage_limit_reached|usage_limit_exceeded|insufficient_quota|quota_exceeded|rate_limit_exceeded|rate_limit_reached|limit_exceeded|spend_control_reached|"){
        co_last_limit=1;if resets_at>0{co_last_reset=resets_at;}
        let reset=co_format_reset(resets_at,now);
        if h_len(reset){return h_cat3("OpenCode Go usage limit reached. Try again at ",reset,".");}
        if h_len(msg){return h_cat("OpenCode Go usage limit reached: ",msg);}
        return "OpenCode Go usage limit reached; retry later.";
    }
    if h_len(msg){
        if eff>0{return h_cat3("OpenCode Go error (HTTP ",h_int(eff),h_cat("): ",msg));}
        return msg;
    }
    if eff>0{return h_cat3("OpenCode Go returned HTTP ",h_int(eff),".");}
    return "OpenCode Go response failed or was incomplete.";
}
fn oc_http_error(status,body){
    let parsed=0;
    if body && h_len(body){parsed=sj_parse(body);}
    return oc_error_message(status,parsed,co_err_now());
}
