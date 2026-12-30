// The SDK currently limits source declarations before its native linker
// can discard unused routines. Walk the flattened, already lowered source.
// Flexscript has named functions only and integer global initializers.
fn bf_bucket(index,key){
    let hash=0;let i=0;
    while load8(key+i){hash=(hash*31+load8(key+i))&255;i=i+1;}
    let slot=index+hash*8;
    if !load64(slot){store64(slot,j_object());}
    return load64(slot);
}
fn bf_follow(index,queue,source,at,limit){
    while at<limit{
        let end=bf_end(source,at);
        if bf_letter(load8(source+at)){
            let key=h_slice(source+at,end-at);let target=j_get(bf_bucket(index,key),key);
            if target && !load64(target+16){store64(target+16,1);h_add(queue,target);}
        }
        at=end;
    }
}
fn bf_reachable(source){
    let index=h_zero(h_take(2048),2048);let entries=h_vec();
    let at=0;let start=0;let depth=0;let item=0;
    while load8(source+at){
        let end=bf_end(source,at);let c=load8(source+at);
        if !depth && bf_word(source,at,end,"fn"){
            let name=bf_space(source,end);let key=h_slice(source+name,bf_end(source,name)-name);
            let table=bf_bucket(index,key);h_assert(!j_get(table,key),h_cat("Duplicate function ",key));
            item=h_zero(h_take(32),32);store64(item,start);store64(item+24,name);
            j_set(table,key,item);h_add(entries,item);
        }
        if c==123{depth=depth+1;}
        if c==125{
            depth=depth-1;
            if !depth{store64(item+8,end);start=end;}
        }
        at=end;
    }
    let queue=h_vec();let root=j_need(bf_bucket(index,"main"),"main");store64(root+16,1);h_add(queue,root);
    // Global lowering directives name their required functions too.
    bf_follow(index,queue,h_data(bf_globals),0,h_size(bf_globals));
    let i=0;
    while i<h_count(queue){
        item=h_at(queue,i);i=i+1;bf_follow(index,queue,source,load64(item),load64(item+8));
    }
    // Monolith emits a named patch routine per dynamic template. Many have
    // exactly the same signature and instructions (e.g. update just the text).
    // Share those routines without merging template IDs or changing keys.
    let patches=j_object();let aliases=j_object();let out=h_buffer();i=0;
    while i<h_count(entries){
        item=h_at(entries,i);i=i+1;
        if load64(item+16){
            let name=load64(item+24);let keep=1;
            if h_starts(source+name,"_mono_patch_"){
                let end=bf_end(source,name);let key=h_slice(source+name,end-name);
                let body=h_slice(source+end,load64(item+8)-end);let first=j_get(patches,body);
                if first{j_set(aliases,key,first);keep=0;}else{j_set(patches,body,j_string(key));}
            }
            if keep{h_append(out,source+load64(item),load64(item+8)-load64(item));h_text(out,"\n");}
        }
    }
    return bf_rewrite(h_data(out),aliases);
}
