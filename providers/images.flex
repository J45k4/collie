import "../lib/state.flex";
// Expand private media snapshots only while building a provider request.
// Session history, checkpoints and UI state retain metadata and IDs only.
fn ci_base64(data,n){let out=alloc(((n+2)/3)*4+1);let abc="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";let at=0;let i=0;while i<n{let x=load8(data+i)<<16;if i+1<n{x=x|(load8(data+i+1)<<8);}if i+2<n{x=x|load8(data+i+2);}store8(out+at,load8(abc+((x>>18)&63)));store8(out+at+1,load8(abc+((x>>12)&63)));let a=61;let b=61;if i+1<n{a=load8(abc+((x>>6)&63));}if i+2<n{b=load8(abc+(x&63));}store8(out+at+2,a);store8(out+at+3,b);i=i+3;at=at+4;}store8(out+at,0);return out;}
fn ci_views(item){if !h_equal(cj_text(item,"type"),"custom_tool_call_output"){return 0;}let raw=cj_text(item,"output");if load8(raw)!=123{return 0;}let observation=c_json(raw);let views=cj_get(observation,"views");if views && j_kind(views)==3{return views;}return 0;}
// The signed-in Codex endpoint supports input_audio and input_image in tool
// results. Keep time and order explicit so a program can revisit any interval.
fn ci_parts(views){
    let out=j_array();let i=0;
    while i<j_count(views){
        let view=j_at(views,i);let kind=cj_text(view,"type");
        if h_equal(kind,"video"){
            let frames=cj_get(view,"frames");let k=0;
            if frames && j_kind(frames)==3{
                while k<j_count(frames) && k<6{j_push(out,j_at(frames,k));k=k+1;}
            }
            let audio=cj_get(view,"audio");if audio && j_kind(audio)==4{j_push(out,audio);}
        }else if h_equal(kind,"image") || h_equal(kind,"audio"){j_push(out,view);}
        i=i+1;
    }
    return out;
}
fn ci_id(part){
    if h_equal(cj_text(part,"type"),"audio"){return h_cat("wav_",cj_text(part,"audio_id"));}
    return cj_text(part,"image_id");
}
fn ci_tokens(messages,anchor){
    let n=0;let i=anchor;if i<0{i=0;}
    while i<j_count(messages){
        let views=ci_views(j_at(messages,i));if views{
            let parts=ci_parts(views);let k=0;while k<j_count(parts){
                let part=j_at(parts,k);
                if h_equal(cj_text(part,"type"),"audio"){n=n+32+(cj_int(part,"duration_ms")+49)/50;}
                else{n=n+4096;}
                k=k+1;
            }
        }
        i=i+1;
    }
    return n;
}
fn ci_text(output,text){
    let part=j_object();j_set(part,"type",j_string("input_text"));j_set(part,"text",j_string(text));j_push(output,part);return 1;
}
fn ci_insert(output,part,chosen,sent){
    let id=ci_id(part);let url=j_get(chosen,id);let audio=h_equal(cj_text(part,"type"),"audio");
    let label="Image snapshot";
    if audio{label=h_cat3("Audio at ",h_int(cj_int(part,"start_ms"))," ms");}
    else if cj_get(part,"at_ms"){label=h_cat3("Video frame at ",h_int(cj_int(part,"at_ms"))," ms");}
    if j_get(sent,id){return ci_text(output,h_cat(label," matches a snapshot already included in this request."));}
    if !url{return ci_text(output,h_cat(label," omitted (unavailable or beyond the media budget). Request a shorter or more recent view if needed."));}
    j_set(sent,id,j_bool(1));let item=j_object();
    if audio || cj_get(part,"at_ms"){ci_text(output,label);}
    if audio{j_set(item,"type",j_string("input_audio"));j_set(item,"audio_url",url);}
    else{j_set(item,"type",j_string("input_image"));j_set(item,"detail",j_string("auto"));j_set(item,"image_url",url);}
    j_push(output,item);return 1;
}
fn ci_prepare(request){
    let input=j_need(request,"input");let chosen=j_object();let sent=j_object();let used=0;
    let budget=(8388608-h_len(j_dump(request))-32768)*3/4;if budget<0{budget=0;}if budget>4194304{budget=4194304;}
    let i=j_count(input);
    while i && used<budget{
        i=i-1;let views=ci_views(j_at(input,i));
        if views{
            let parts=ci_parts(views);let k=j_count(parts);while k && used<budget{
                k=k-1;let part=j_at(parts,k);let id=ci_id(part);
                if h_len(id) && !j_get(chosen,id){
                    let size=alloc(8);let bytes=ci_load(id,size);
                    if bytes>0 && load64(size)>0 && load64(size)<=budget-used{
                        let prefix="data:image/jpeg;base64,";
                        if h_equal(cj_text(part,"type"),"audio"){prefix="data:audio/wav;base64,";}
                        j_set(chosen,id,j_string(h_cat(prefix,ci_base64(bytes,load64(size)))));used=used+load64(size);
                    }
                }
            }
        }
    }
    i=0;while i<j_count(input){
        let item=j_at(input,i);let views=ci_views(item);
        if views{
            let output=j_array();ci_text(output,cj_text(item,"output"));let parts=ci_parts(views);let k=0;
            while k<j_count(parts){ci_insert(output,j_at(parts,k),chosen,sent);k=k+1;}
            if j_count(output)>1{j_set(item,"output",output);}
        }
        i=i+1;
    }
    return request;
}
