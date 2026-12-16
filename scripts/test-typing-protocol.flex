// Diagnostic only. Group text-input-v3 events per proxy and retain clears
// of a previous composition as meaningful transactions.
import "lib/qa-wayland.flex";

fn tp_count(obj,key){qa_num(obj,key,cj_int(obj,key)+1);}
fn tp_text(args){
    if h_starts(args,"nil") || h_starts(args,"null"){return 0;}
    h_assert(load8(args)==34 && h_len(args)>=2,"Unexpected text argument");return load8(args+1)!=34;
}
fn tp_nonzero(args){
    let i=0;while load8(args+i){if load8(args+i)>=49 && load8(args+i)<=57{return 1;}i=i+1;}return 0;
}
fn tp_parse(line,pending,counts,categories,transactions){
    let prefix="zwp_text_input_v3";let off=h_find(line,prefix);if off<0{return 0;}
    let start=line+off+h_len(prefix);if load8(start)!=35 && load8(start)!=64{return 0;}start=start+1;
    let i=0;while load8(start+i)>=48 && load8(start+i)<=57{i=i+1;}
    if !i || load8(start+i)!=46{return 0;}
    let proxy=h_slice(start,i);let name=start+i+1;let paren=h_find(name,"(");if paren<1{return 0;}
    let op=h_slice(name,paren);let rest=name+paren+1;let n=h_len(rest);
    while n>0 && load8(rest+n-1)!=41{n=n-1;}if !n{return 0;}
    let args=h_trim(h_slice(rest,n-1));tp_count(counts,op);
    let st=cj_get(pending,proxy);
    if !st{st=j_object();j_set(pending,proxy,st);}
    let events=cj_array(st,"events");
    if h_equal(op,"preedit_string") || h_equal(op,"commit_string") || h_equal(op,"delete_surrounding_text"){
        j_push(events,j_string(op));
        if h_equal(op,"preedit_string"){qa_flag(st,"preedit",tp_text(args));}
        else if h_equal(op,"commit_string"){qa_flag(st,"commit",tp_text(args));}
        else{qa_flag(st,"delete",tp_nonzero(args));}
    }else if h_equal(op,"done"){
        let composing=cj_int(st,"composing");let category="bare_ack";
        if j_count(events){category="empty_values";}
        if composing || cj_int(st,"commit") || cj_int(st,"preedit") || cj_int(st,"delete"){category="edits_or_preedit_clear";}
        tp_count(categories,category);
        let item=qa_num(qa_str(j_object(),"proxy",proxy),"serial",h_number(args));
        j_set(item,"events",events);qa_str(item,"category",category);qa_flag(item,"prior_preedit",composing);j_push(transactions,item);
        j_set(pending,proxy,qa_flag(j_object(),"composing",cj_int(st,"preedit")));
    }
}
fn tp_summary(matched,backend){
    let path=qa_bin(h_cat3("matched/typing-",backend,".stderr.log"));let trace=h_read(path);
    let pending=j_object();let counts=j_object();let categories=j_object();let transactions=j_array();let from=0;let i=0;
    while load8(trace+i){
        if load8(trace+i)==10{tp_parse(h_slice(trace+from,i-from),pending,counts,categories,transactions);from=i+1;}i=i+1;
    }
    if i>from{tp_parse(trace+from,pending,counts,categories,transactions);}
    let row=qa_find(j_need(matched,"rows"),"backend",backend);h_assert(row,"Missing typing run");
    let summary=qa_str(j_object(),"backend",backend);j_set(summary,"protocol_counts",counts);j_set(summary,"done_categories",categories);
    qa_num(summary,"measured_polled_events",wl_sample(row,"counters",14));qa_num(summary,"verified_typing_updates",j_n(row,"typing_verified_updates"));
    j_set(summary,"transactions",transactions);qa_str(summary,"trace_sha256",h_sha(path));
    qa_line(h_cat3(backend," typing transactions ",j_dump(categories)));return summary;
}
fn main(argc,argv){
    wl_start(argc,argv,0,1);h_setenv("WAYLAND_DEBUG","1");h_timeout=100000;
    let bench=h_real(wl_required("--benchmark"));let tool=h_join(h_dir(h_real(load64(argv))),"test-presentation-pair");
    let args=h_args(tool,"--benchmark",bench,"--session",wl_required("--session"),"--scenes");
    h_add(args,"typing");qa_pair(args,"--replay-interval-ms","23");qa_pair(args,"--out",qa_bin("matched"));
    h_check(h_run(args),0,0);let matched=qa_load(qa_bin("matched/report.json"));
    let rows=qa_one(tp_summary(matched,"sdl2"));j_push(rows,tp_summary(matched,"wayland"));
    let report=qa_flag(qa_flag(j_object(),"diagnostic_only",1),"performance_acceptance",0);
    j_set(report,"rows",rows);qa_flag(report,"wayland_debug",1);
    qa_str(report,"binary_sha256",h_sha(bench));qa_str(report,"source_sha256",h_sha("scripts/test-typing-protocol.flex"));
    j_save(qa_bin("report.json"),report);return 0;
}
