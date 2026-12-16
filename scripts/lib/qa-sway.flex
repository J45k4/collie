// Always pass the private IPC socket explicitly to swaymsg.
import "qa-wayland.flex";

fn qs_ipc(a,b){
    let socket=j_s(wl_session,"SWAYSOCK");let runtime=j_s(wl_session,"XDG_RUNTIME_DIR");
    h_assert(h_equal(h_dir(socket),runtime) && (load64(qa_stat(socket)+24)&0xf000)==0xc000,"Invalid private Sway socket");
    let args=h_args(wl_required("--swaymsg"),"-s",socket,"-r",a,b);
    let response=c_json(h_out(h_check(qa_wait(h_spawn(args,"",0),5000),0,0)));
    if j_kind(response)==3{
        let i=0;while i<j_count(response){
            let row=j_at(response,i);if j_get(row,"success"){h_assert(j_n(row,"success"),"Sway IPC command failed");}i=i+1;
        }
    }
    return response;
}
fn qs_nodes(node,list){
    j_push(list,node);let group=0;
    while group<2{
        let key="nodes";if group{key="floating_nodes";}let nodes=cj_get(node,key);let i=0;
        while nodes && i<j_count(nodes){qs_nodes(j_at(nodes,i),list);i=i+1;}group=group+1;
    }return list;
}
fn qs_tree(){return qs_nodes(qs_ipc("-t","get_tree"),j_array());}
fn qs_by_id(nodes,key,id){
    let match=0;let i=0;while i<j_count(nodes){
        let item=j_at(nodes,i);if cj_int(item,key)==id{h_assert(!match,"Ambiguous Sway window");match=item;}i=i+1;
    }return match;
}
fn qs_read(path){
    if !h_exists(path){return 0;}let text=h_trim(h_read(path));
    if !h_starts(text,"{") || !qa_suffix(text,"}"){return 0;}return c_json(text);
}
fn qs_ready(app,path,step,ms){
    let end=net_now()+ms;
    while net_now()<end && !h_pump(app,15){
        let item=qs_read(path);if item && (step<0 || cj_int(item,"step")==step){return item;}
    }
    wl_log("client",app);h_die(h_cat("Timed out waiting for ",path));
}
