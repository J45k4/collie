// Collie's desktop surface painter. Share corner textures by physical size
// and colour, so a resize, a long chat or a blinking caret needs no new mask.
// The cache belongs to this window and is released before its renderer.
import "../flexscript/libs/ui/desktop.flex";
global cd_corners=0;
global cd_corner_next=0;
global cd_hover_message=0;
global cd_mouse_target=0;
global cd_mouse_identity=0;
global cd_key_focus=0;
// Secondary controls participate in hit testing and Tab traversal even
// when not painted. Thread counts and Collie's reply affordance stay visible.
fn cd_message_at(node){
    while node && node!=ud_mount{
        let parent=load64(node+24);if !parent || parent==ud_mount{return 0;}
        if h_has(load64(parent),"-timeline"){return node;}node=parent;
    }
    return 0;
}
fn cd_quiet_action(node){
    if load64(node+8)!=2 || node==ud_focus{return 0;}
    let action=ud_string(load64(node+16),"action");
    if !h_equal(action,"copy") && !h_equal(action,"open_thread"){return 0;}
    let row=load64(node+24);if !row || row==ud_mount || ud_focus_within(row){return 0;}
    if !h_has(load64(row),"-user-tools") && !(h_equal(action,"copy") && h_has(load64(row),"-actions")){return 0;}
    return load64(row+24)!=cd_hover_message;
}
fn cd_surface_event(event){
    let kind=gui_event_kind(event);
    if kind==GUI_KEY_DOWN && gui_event_code(event)==43{cd_key_focus=1;}
    if kind==GUI_MOUSE_DOWN{cd_key_focus=0;}
    if kind!=GUI_MOUSE_MOVE && kind!=GUI_MOUSE_DOWN && kind!=GUI_FOCUS{return 0;}
    let hit=0;let tag=0;let message=0;
    if kind!=GUI_FOCUS && ud_nodes{
        let over=ud_at(gui_event_x(event),gui_event_y(event));hit=ud_action_node(over);message=cd_message_at(over);
        if hit && ud_enabled(hit){tag=load64(hit+192);}else{hit=0;}
    }
    if message!=cd_hover_message{cd_hover_message=message;ud_dirty=1;}
    if hit!=cd_mouse_target || tag!=cd_mouse_identity{cd_mouse_target=hit;cd_mouse_identity=tag;ud_dirty=1;}
    return 0;
}
fn cd_corner_clear(entry){
    let i=0;while i<4{let t=entry+32+8*i;if load64(t){gui_texture_close(load64(t));store64(t,0);}i=i+1;}
    store64(entry,0);return 0;
}
fn cd_surface_close(){
    if cd_corners{let i=0;while i<48{cd_corner_clear(cd_corners+i*64);i=i+1;}
        syscall(11,cd_corners,48*64,0,0,0,0);cd_corners=0;cd_corner_next=0;}
    return 0;
}
fn cd_corner_texture(pixels,n){
    let renderer=load64(gui__canvas(ud_window)+8);
    if gui__native{return gr_texture(renderer,n,n,pixels,0,1);}
    let t=gui__call("SDL_CreateTexture",renderer,0x16762004,0,n,n,0);
    if !t{return 0;}
    if gui__int("SDL_UpdateTexture",t,0,pixels,n*4,0,0)!=0{gui_texture_close(t);return 0;}
    gui__int("SDL_SetTextureBlendMode",t,1,0,0,0,0);gui__int("SDL_SetTextureScaleMode",t,1,0,0,0,0);return t;
}
// Coverage on an 8x8 grid, sampling only the one-pixel band on the arc.
// All distances are measured from the centre toward the outer corner.
fn cd_coverage(x,y,r){
    if r<=0 || x*x+y*y>=r*r{return 0;}
    if (x+1)*(x+1)+(y+1)*(y+1)<=r*r{return 64;}
    let hits=0;let limit=r*r*256;let v=y*16+1;
    while v<y*16+16{
        let u=x*16+1;while u<x*16+16{if u*u+v*v<=limit{hits=hits+1;}u=u+2;}v=v+2;
    }
    return hits;
}
// Straight RGBA for both the Wayland and SDL texture upload paths. Mixing
// the stroke and fill in one sample avoids a dark gap at their shared edge.
fn cd_corner_pixel(x,y,n,b,ink,bg){
    let outer=cd_coverage(x,y,n);let inner=outer;
    if b<0{inner=64-outer;outer=inner;}else if b{inner=cd_coverage(x,y,n-b);}
    let a=(outer-inner)*((ink>>24)&255);let c=inner*((bg>>24)&255);let total=a+c;
    if !total{return 0;}
    let red=(((ink>>16)&255)*a+((bg>>16)&255)*c)/total;
    let green=(((ink>>8)&255)*a+((bg>>8)&255)*c)/total;
    let blue=((ink&255)*a+(bg&255)*c)/total;
    return red|(green<<8)|(blue<<16)|(((total+32)/64)<<24);
}
fn cd_corner_set(n,b,ink,bg){
    if !cd_corners{cd_corners=alloc(48*64);if cd_corners<=0{cd_corners=0;return 0;}}
    let i=0;while i<48{
        let e=cd_corners+i*64;
        if load64(e)==n && load64(e+8)==b && load64(e+16)==ink && load64(e+24)==bg{return e;}
        i=i+1;
    }
    let stride=n*n*4;let pixels=alloc(stride*4);if pixels<=0{return 0;}
    let e=cd_corners+cd_corner_next*64;cd_corner_next=(cd_corner_next+1)%48;cd_corner_clear(e);
    let y=0;while y<n{let x=0;while x<n{
        let pixel=cd_corner_pixel(x,y,n,b,ink,bg);
        bytes_store32(pixels+((n-1-y)*n+n-1-x)*4,pixel);
        bytes_store32(pixels+stride+((n-1-y)*n+x)*4,pixel);
        bytes_store32(pixels+stride*2+(y*n+n-1-x)*4,pixel);
        bytes_store32(pixels+stride*3+(y*n+x)*4,pixel);
        x=x+1;
    }y=y+1;}
    i=0;let ok=1;while i<4{
        let tex=cd_corner_texture(pixels+i*stride,n);store64(e+32+i*8,tex);if !tex{ok=0;}i=i+1;
    }
    syscall(11,pixels,stride*4,0,0,0,0);
    if !ok{cd_corner_clear(e);return 0;}
    store64(e,n);store64(e+8,b);store64(e+16,ink);store64(e+24,bg);return e;
}
fn cd_arcs(x,y,w,h,r,b,ink,bg){
    let n=ud_min(128,ud_max(1,ud_pixels(r)));let stroke=b;
    if b>0{stroke=ud_max(1,(n*b+r/2)/r);}
    let e=cd_corner_set(n,stroke,ink,bg);if !e{return 0;}
    gui_texture_draw(ud_window,load64(e+32),x,y,r,r);
    gui_texture_draw(ud_window,load64(e+40),x+w-r,y,r,r);
    gui_texture_draw(ud_window,load64(e+48),x,y+h-r,r,r);
    gui_texture_draw(ud_window,load64(e+56),x+w-r,y+h-r,r,r);
    return 1;
}
fn cd_fill(x,y,w,h,color){
    if w>0 && h>0 && (color>>24){return gui_canvas_rgba(ud_window,x,y,w,h,color);}return 0;
}
fn cd_surface(x,y,w,h,r,b,ink,bg){
    if w<=0 || h<=0 || (!b && !(bg>>24)){return 0;}
    let limit=ud_min(w/2,h/2);b=ud_max(0,ud_min(b,limit));r=ud_max(0,ud_min(r,limit));if !b{ink=0;}
    if r && (r<b || !cd_arcs(x,y,w,h,r,b,ink,bg)){r=0;}
    if !r && !b{return cd_fill(x,y,w,h,bg);}
    let cut=ud_max(b,r);
    if b{
        cd_fill(x+r,y,w-r*2,b,ink);cd_fill(x+r,y+h-b,w-r*2,b,ink);
        cd_fill(x,y+cut,b,h-cut*2,ink);cd_fill(x+w-b,y+cut,b,h-cut*2,ink);
    }
    cd_fill(x+b,y+cut,w-b*2,h-cut*2,bg);
    if r>b{cd_fill(x+r,y+b,w-r*2,r-b,bg);cd_fill(x+r,y+h-r,w-r*2,r-b,bg);}
    return 1;
}
fn cd_widget(node,x,y,w,h,r,b,ink,bg){
    cd_surface(x,y,w,h,r,b,ink,bg);
    if node==cd_mouse_target && load64(node+192)==cd_mouse_identity && load64(node+8)!=8 && h<=88 && w>=24{
        cd_surface(x,y,w,h,ud_max(8,r),0,0,0x0dffffff);
    }
    if node==ud_focus && cd_key_focus && load64(node+8)!=8 && h_len(ud_string(load64(node+16),"action")){
        cd_surface(x,y,w,h,ud_max(6,r),2,0xffbbdfa7,0);
    }
    return 0;
}
fn cd_image_edges(node,x,y,w,h,r){
    if r<=0 || load64(node+224)>100{return 0;}
    r=ud_min(r,ud_min(w/2,h/2));if !r{return 0;}
    let parent=load64(node+24);while parent && parent!=ud_mount{
        let color=ud_color(ud_s(parent,"background"),0);
        if (color>>24)==255{return cd_arcs(x,y,w,h,r,-1,0,color);}
        parent=load64(parent+24);
    }
    return 0;
}
