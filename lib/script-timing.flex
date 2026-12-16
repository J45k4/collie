// Per-call active time, separate from the VM's instruction and CPU limits.
import "state.flex";

fn timing_action(mode){
    return h_equal(mode,"pause") || h_equal(mode,"stop") || h_equal(mode,"agent");
}
fn timing_valid(ms,mode){return ms>=250 && ms<=300000 && timing_action(mode);}
fn timing_label(ms){
    if ms%1000{return h_cat(h_int(ms)," ms");}
    return h_cat(h_int(ms/1000)," s");
}
fn timing_policy(ms,mode){
    let out=j_object();j_set(out,"ms",j_int(ms));j_set(out,"mode",j_string(mode));return out;
}
// Only the first nonblank line of the actual tool input can declare a budget.
// No interpretation of strings, printed data, attachments, or later comments.
fn timing_parse(source){
    let p=source;
    while load8(p)==32 || load8(p)==9 || load8(p)==10 || load8(p)==13{p=p+1;}
    if !h_starts(p,"// collie:"){return timing_policy(30000,"pause");}
    p=p+10;while load8(p)==32{p=p+1;}
    let n=0;
    while load8(p)>=48 && load8(p)<=57{
        n=n*10+load8(p)-48;if n>300000{return 0;}p=p+1;
    }
    if h_starts(p,"ms "){p=p+3;}
    else if h_starts(p,"s "){n=n*1000;p=p+2;}else{return 0;}
    while load8(p)==32{p=p+1;}
    let start=p;while load8(p)>=97 && load8(p)<=122{p=p+1;}
    let mode=h_slice(start,p-start);
    while load8(p)==32 || load8(p)==9 || load8(p)==13{p=p+1;}
    if (load8(p) && load8(p)!=10) || !timing_valid(n,mode){return 0;}
    return timing_policy(n,mode);
}
fn timing_resolve(override,source){
    if timing_valid(cj_int(override,"ms"),cj_text(override,"mode")){return override;}
    return timing_parse(source);
}
