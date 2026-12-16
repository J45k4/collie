// The ChatGPT Codex endpoint uses the client-managed form of persistent mode.
// Match openai/codex rust-v0.177.4, protocol/src/openai_models/reasoning_effort.rs
// and core/src/session/time_reminder.rs. The public API's hosted clock is not
// available on this transport. Collie supplies the time on every model step.
import "../lib/chat-model.flex";
import "../flexscript/lib/net/civil-time.flex";
import "../lib/state.flex";

fn co_now() {
    let ts=h_take(16);
    h_assert(syscall(228,0,ts,0,0,0,0)==0,"Cannot read the system clock.");
    return load64(ts);
}
fn co_two(n) {if n<10 {return h_cat("0",h_int(n));}return h_int(n);}
fn co_utc(seconds) {
    let tm=h_take(40);
    h_assert(ct_gmtime(seconds,tm,40),"Invalid UTC time.");
    let out=h_buffer();
    h_text(out,h_int((load64(tm+20)&0xffffffff)+1900));
    h_text(out,"-");h_text(out,co_two((load64(tm+16)&0xffffffff)+1));
    h_text(out,"-");h_text(out,co_two(load64(tm+12)&0xffffffff));
    h_text(out," ");h_text(out,co_two(load64(tm+8)&0xffffffff));
    h_text(out,":");h_text(out,co_two(load64(tm+4)&0xffffffff));
    h_text(out,":");h_text(out,co_two(load64(tm)&0xffffffff));
    h_text(out," UTC");return h_data(out);
}
fn co_deadline(start,now) {
    // A turn has a rolling 24-hour budget, refreshed every 12 hours. Tool
    // calls, feedback and compaction share the original turn's time anchor.
    if start<=0 || start>now {start=now;}
    return start+((now-start)/43200)*43200+86400;
}
fn co_persistent(request,start,now) {
    // "disabled" switches off the fixed effort budget for Codex Persistent.
    j_set(j_need(request,"reasoning"),"effort",j_string("disabled"));
    let text=h_buffer();
    h_text(text,"<persistent_mode>\nKeep working on the user's task through implementation and verification. Try another approach when blocked. Before finishing, check whether another step within scope would materially improve the result. Respect permissions and stop when the task is complete, the user stops it, or you need their input. Never invent results or retry an uncertain side effect. Use the time available as needed. Give brief progress updates during longer tasks.\n");
    h_text(text,"The task deadline is ");h_text(text,co_utc(co_deadline(start,now)));
    h_text(text,". Collie refreshes the deadline every 12 hours and supplies the current time on each request.\n</persistent_mode>\n<current_time_reminder>It is ");
    h_text(text,co_utc(now));h_text(text,".</current_time_reminder>");
    // Append volatile context after the reusable history. It stays off the
    // transcript, out of the VM archive and out of compaction's retained turns.
    let item=j_object();j_set(item,"role",j_string("developer"));j_set(item,"content",j_string(h_data(text)));
    j_push(j_need(request,"input"),item);return request;
}
