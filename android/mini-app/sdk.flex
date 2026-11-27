// Collie Mini-OS App SDK. Imported automatically by every Mini-App's entry.flex.
// A Mini-App only needs to define:
//   view app_view() { ... }
//   fn app_event(action, key, type, value, id) { ... return app_none(); }
import ".flexscript/libs/ui/runtime.flex";
import "lib/state.flex";

global app_state=0;
global app_now_ms=0;
global app_event_raw=0;

fn app_copy_json(v){if !v{return j_object();}return c_json(j_dump(v));}
fn app_s(key){return cj_text(app_state,key);}
fn app_n(key){return cj_int(app_state,key);}
fn app_a(key){return cj_array(app_state,key);}
fn app_get(key){return cj_get(app_state,key);}
fn app_set_s(key,val){j_set(app_state,key,j_string(val));return 0;}
fn app_set_n(key,val){j_set(app_state,key,j_int(val));return 0;}
fn app_set(key,node){j_set(app_state,key,node);return 0;}
fn app_set_tick(ms){j_set(app_state,"_tick_ms",j_int(ms));return 0;}
fn app_now(){return app_now_ms;}
fn app_event_bool(){if !app_event_raw{return 0;}if j_kind(app_event_raw)==5 || j_kind(app_event_raw)==1{return j_value(app_event_raw)!=0;}return 0;}
fn app_key(prefix,index){return m_cat(prefix,m_int(index));}
fn app_indices(arr){
    let out=ui_items();if !arr || j_kind(arr)!=3{return out;}
    let n=j_count(arr);if n>200{n=200;}
    let i=0;while i<n{ui_item_add(out,i);i=i+1;}return out;
}
fn app_cmd(kind){let c=j_object();j_set(c,"kind",j_string(kind));return c;}
fn app_none(){return app_cmd("none");}
fn app_close(){return app_cmd("close");}
fn app_copy(text){let c=app_cmd("copy");j_set(c,"text",j_string(text));return c;}
fn app_notice(text){let c=app_cmd("notice");j_set(c,"text",j_string(text));return c;}
fn app_ask_collie(prompt){let c=app_cmd("ask_collie");j_set(c,"prompt",j_string(prompt));return c;}
fn app_fmt_mmss(total_sec){
    if total_sec<0{total_sec=0;}
    let mins=total_sec/60;let secs=total_sec%60;
    let ms=m_int(mins);if mins<10{ms=m_cat("0",ms);}
    let ss=m_int(secs);if secs<10{ss=m_cat("0",ss);}
    return m_cat(ms,m_cat(":",ss));
}
fn uh_vm_entry(op,text){
    let request=c_json(text);
    let action=cj_text(request,"action");
    app_now_ms=cj_int(request,"now_ms");
    app_state=app_copy_json(cj_get(request,"state"));
    let old=0;let index=0;
    if !c_flag(request,"reset"){old=app_view();index=ui_index;}
    let before=app_state;app_state=app_copy_json(before);
    let command=app_none();
    if h_equal(action,"event"){
        let ev=cj_get(request,"event");
        let key=cj_text(ev,"key");
        let node=ui_find(index,key);
        if !node{return j_dump(c_error("Stale or invalid app UI event."));}
        let bound=load64(node+32);if !bound{bound="";}
        if !h_equal(bound,cj_text(ev,"action")) || load64(node+88)!=cj_int(ev,"action_id"){
            return j_dump(c_error("Stale or invalid app UI binding."));
        }
        let ev_action=cj_text(ev,"action");
        let ev_type=cj_text(ev,"type");
        let ev_id=cj_int(ev,"action_id");
        app_event_raw=cj_get(ev,"value");
        let ev_val=cj_text(ev,"value");
        command=app_event(ev_action,key,ev_type,ev_val,ev_id);
        if !command{command=app_none();}
    }else if h_equal(action,"tick"){
        app_event_raw=0;
        command=app_event("tick","","tick","",0);
        if !command{command=app_none();}
    }else if h_equal(action,"back"){
        app_event_raw=0;
        command=app_event("back","","back","",0);
        if !command{command=app_close();}
    }
    if cj_get(command,"error"){return j_dump(command);}
    let next=app_view();
    let out=j_object();
    j_set(out,"version",j_int(1));
    j_set(out,"state",app_state);
    j_set(out,"ops",j_parse(ui_compiled_diff(old,next,index,ui_index)));
    j_set(out,"command",command);
    return j_dump(out);
}
fn main(){return 0;}
