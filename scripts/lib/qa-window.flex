// Compare the client, the Sway tree and independently captured screen pixels.
import "qa-sway.flex";
import "qa-presentation.flex";

fn qz_window(){return qa_find(qs_tree(),"app_id","org.flexscript.Collie");}
fn qz_size(a,b){return j_n(a,"width")==j_n(b,"width") && j_n(a,"height")==j_n(b,"height");}
fn qz_ready(node,client,step){
    if !step{return !node && !j_n(client,"presents");}
    if !node || !qa_is(node,"name",j_s(client,"title")) || !qz_size(j_need(node,"window_rect"),client){return 0;}
    if step==3{return j_n(node,"fullscreen_mode")==1;}
    if j_n(node,"fullscreen_mode"){return 0;}
    if step==7{return qa_is(node,"type","con") && (j_n(client,"state")&480)!=0;}
    let w=800;let h=500;
    if step==1 || step==6{w=640;h=420;}if step==8{w=400;h=260;}
    return j_n(client,"width")==w && j_n(client,"height")==h;
}
fn qz_box(image,color){
    let w=image_width(image);let h=image_height(image);let x0=w;let y0=h;let x1=0;let y1=0;let y=0;
    while y<h{
        let row=image_pixels(image)+y*image_stride(image);let x=0;
        while x<w{
            if qa_color(row,w,x,0)==color{
                if x<x0{x0=x;}if x>=x1{x1=x+1;}if y<y0{y0=y;}y1=y+1;
            }x=x+1;
        }y=y+1;
    }
    h_assert(x0<x1 && y0<y1,"Compositor marker missing");
    return j_push(j_push(j_push(qa_one(j_int(x0)),j_int(y0)),j_int(x1)),j_int(y1));
}
fn qz_near(actual,logical,w,pixels){
    let delta=actual*w-logical*pixels;
    h_assert(delta>=0-w && delta<=w,"Compositor stretched fixed-size window contents");
}
fn qz_pixels(live,step){
    let path=qa_bin(h_cat3("peer-",h_int(step),".png"));h_ok(h_args("grim","-o","HEADLESS-1",path,0,0));
    let ctx=image_context();let raw=h_read(path);let image=image_decode(ctx,raw,h_file_size);
    h_assert(image && image_stride(image)==image_width(image)*4,"Cannot decode compositor screenshot");
    let red=qz_box(image,0xe05040);let green=qz_box(image,0x40d070);image_free(image);image_context_free(ctx);
    let w=j_n(live,"width");let pw=j_n(live,"pixel_width");let axis=0;
    while axis<2{
        let length=w;if axis{length=j_n(live,"height");}
        let a=j_value(j_at(red,axis));let b=j_value(j_at(green,axis));qz_near(b-a,length-32,w,pw);
        qz_near(j_value(j_at(red,axis+2))-a,32,w,pw);qz_near(j_value(j_at(green,axis+2))-b,32,w,pw);axis=axis+1;
    }
    return j_set(j_set(j_set(j_object(),"live",live),"red",red),"green",green);
}
fn qz_command(text){return qs_ipc(h_cat("[app_id=\"org.flexscript.Collie\"] ",text),0);}
fn qz_test(binary){
    qs_ipc("for_window [app_id=\"org.flexscript.Collie\"] floating enable",0);h_setenv("WAYLAND_DEBUG","1");
    let checkpoint=qa_path("checkpoint.json");let prefix=qa_path("ack");let rows=j_array();
    let app=h_spawn(h_args(binary,checkpoint,prefix,qa_bin("capture-"),qa_bin("result.json"),"--size-only"),"",0);
    let step=0;
    while step<9{
        let item=qs_ready(app,checkpoint,step,10000);let end=net_now()+3000;let node=qz_window();
        while !qz_ready(node,item,step) && net_now()<end{h_pump(app,20);node=qz_window();}
        h_assert(qz_ready(node,item,step),h_cat("Independent Sway geometry differs at step ",h_int(step)));
        let ack=h_cat3(prefix,".",h_int(step));let probe=h_cat(ack,".probe");let peer=0;let pixels=0;
        if step==1 || step==2{
            qz_command("resize set width 1000 px height 700 px");h_save(probe,"paint");
            let live=qs_ready(app,h_cat(probe,".json"),-1,3000);h_assert(qz_size(live,item),"Client accepted forced bounds");
            h_sleep(100);peer=qz_window();pixels=qz_pixels(live,step);
        }
        if step==6{
            qz_command("floating disable");peer=qz_window();let temp=h_cat(probe,".tmp");j_save(temp,j_need(peer,"window_rect"));
            h_assert(!syscall(82,temp,probe,0,0,0,0),"Could not publish tiled size");
            let live=qs_ready(app,h_cat(probe,".json"),-1,3000);peer=qz_window();
            h_assert((j_n(live,"state")&480) && qa_is(peer,"type","con") && qz_size(live,j_need(peer,"window_rect")),"Tiled window bounds differ");
            pixels=j_set(j_object(),"tiled_probe",live);
        }
        if step==7{qz_command("floating enable");}
        let row=j_set(j_object(),"client",item);
        if !node{node=j_node(0,0);}if !peer{peer=j_node(0,0);}if !pixels{pixels=j_node(0,0);}
        j_set(row,"compositor",node);j_set(row,"independent_resize",peer);j_set(row,"composed_pixels",pixels);
        j_push(rows,row);j_save(qa_bin("observations.json"),rows);h_save(ack,"ack");step=step+1;
    }
    wl_finish("client",app,5000,0);let version=wp_number(h_err(app),"\"xdg_wm_base\", ");if version>6{version=6;}
    h_assert(version,"Missing xdg_wm_base advertisement");step=0;
    while step<9{
        h_assert(j_n(j_need(j_at(rows,step),"client"),"xdg_version")==version,"Negotiated wrong XDG version");step=step+1;
    }
    return qa_pass("Independent compositor geometry, corner pixels and tiled bounds");
}
