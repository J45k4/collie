// Permanent service memory. A display owns its process, bounded shared
// buffer, sequence numbers and grant lifetime. A change to the viewer
// must never redirect a worker waiting for pixels or a model response.
global box_table=0;
global box_focus=1;
global box_nonce=0;
global box_view_revision=0;
fn bx_slot(n){
    if n<1 || n>3{return 0;}
    if !box_table{box_table=h_zero(alloc(288),288);}
    return box_table+(n-1)*96;
}
fn bx_current(){return bx_slot(box_focus);}
fn bx_number(d){return (d-box_table)/96+1;}
fn bx_proc(d){return load64(d);}
fn bx_src(d){return load64(d+8);}
fn bx_seq(d){return load64(d+16);}
fn bx_seen(d){return load64(d+24);}
fn bx_at(d){return load64(d+32);}
fn bx_revoked(d){return load64(d+40);}
fn bx_manual(d){return load64(d+48);}
fn bx_phone(d){return load64(d+56);}
fn bx_device(d){return load64(d+64);}
fn bx_profile(d){return load64(d+72);}
fn bx_from_chat(d){return load64(d+80);}
fn bx_generation(d){return load64(d+88);}
fn bx_bind(d){box_nonce=box_nonce+1;store64(d+88,box_nonce);return 0;}
fn bx_count(){
    let i=1;let count=0;
    while i<=3{if bx_proc(bx_slot(i)){count=count+1;}i=i+1;}
    return count;
}
fn bx_private(){
    let d=bx_current();return bx_phone(d) || bx_profile(d) || bx_count()>1 || (bx_proc(d) && box_focus!=1);
}
fn bx_owned(d){return bx_proc(d) && h_equal(sh_leaf(sv_s("root")),box_owner);}
fn bx_connected(d){return bx_owned(d) && !bx_revoked(d) && bx_seen(d)>0 && (!scm_hub || h_equal(scm_active(),box_owner));}
fn bx_live(d){return bx_connected(d) && !bx_manual(d);}
fn box_owned(){return bx_owned(bx_current());}
fn box_connected(){return bx_connected(bx_current());}
fn box_live(){return bx_live(bx_current());}
fn bx_matches(command){
    let d=bx_current();let generation=cj_int(command,"box_generation");
    if generation{return generation==bx_generation(d) && cj_int(command,"box_slot")==box_focus;}
    // The existing web channel addresses a single guest and is separately
    // versioned. It never has access to a saved profile or a parallel group.
    return !bx_proc(d) || (cj_int(command,"from_web") && !bx_private());
}
fn bx_sibling(d){
    let n=1;
    while n<=3{
        let other=bx_slot(n);
        if other!=d && bx_proc(other) && !bx_revoked(other){return n;}
        n=n+1;
    }
    return 0;
}
fn bx_can_launch(n,task){
    let d=bx_slot(n);
    if !d || !box_linux || bx_phone(bx_current()) || (bx_count() && !box_owned()){return 0;}
    if bx_proc(d){return bx_live(d);}
    return !(cj_int(task,"started_browsers")&(1<<(n-1)));
}
fn bx_launch_apps(apps,task){
    if !cj_get(apps,"browser"){return apps;}
    let out=sh_without(apps,"browser");let i=1;
    while i<=3{
        if bx_can_launch(i,task){
            let id="browser";if i>1{id=h_cat("browser:",h_int(i));}
            let d=bx_slot(i);let label="New Firefox guest";
            if bx_proc(d){label="Shared Firefox guest";}
            if bx_profile(d)==1{label="Shared Personal Firefox";}
            if bx_profile(d)==2{label="Shared Work Firefox";}
            sh_s(out,id,h_cat3(label," · Browser ",h_int(i)));
        }
        i=i+1;
    }
    return out;
}
fn bx_config(config,task){
    // Once there were multiple displays, a delayed unnumbered click must
    // not become valid just because another display has since closed.
    if box_owned() && bx_count()>1{sh_b(task,"multi_browser",1);}
    if cj_int(task,"multi_browser"){sh_b(config,"parallel_browsers",1);}
    if !box_owned() || bx_phone(bx_current()){return 0;}
    let sessions=j_object();let n=1;
    while n<=3{
        let d=bx_slot(n);
        if bx_live(d){
            let row=j_object();sh_s(row,"display",h_int(bx_generation(d)));sh_s(row,"turn",cj_text(task,"turn"));
            sh_b(row,"saved",bx_profile(d)!=0);sh_n(row,"owner",0);j_set(sessions,h_int(n),row);
        }
        n=n+1;
    }
    j_set(config,"browser_sessions",sessions);
    if !cj_int(task,"multi_browser") && cj_get(sessions,h_int(box_focus)){
        sh_s(config,"delegation_target","desktop");sh_n(config,"browser_default",box_focus);
        sh_b(config,"box_saved",bx_profile(bx_current())!=0);
    }
    return 0;
}
fn bx_facts(data){
    let running=box_owned() && !bx_revoked(bx_current());let d=bx_current();
    sh_b(data,"box_running",running);sh_b(data,"box_manual",running && bx_manual(d));
    sh_b(data,"phone_device",running && bx_phone(d) && bx_device(d));
    let n=0;let generation=0;let profile=0;let slots=j_array();
    if running{
        n=box_focus;profile=bx_profile(d);generation=bx_generation(d);
        if !bx_phone(d){
            let i=1;
            while i<=3{
                let b=bx_slot(i);
                if bx_proc(b) && !bx_revoked(b){
                    let row=j_object();sh_n(row,"slot",i);sh_n(row,"profile",bx_profile(b));sh_b(row,"manual",bx_manual(b));
                    sh_n(row,"generation",bx_generation(b));j_push(slots,row);
                }
                i=i+1;
            }
        }
    }
    sh_n(data,"box_slot",n);sh_n(data,"box_generation",generation);sh_n(data,"box_profile",profile);
    j_set(data,"box_slots",slots);return data;
}
