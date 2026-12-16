// Real renderer tests. Each replay launches the packaged GUI in a private
// profile. Capture, state and layout all come from the same completed run.
import "qa.flex";
import "../../flexscript/libs/image.flex";

global qa_state=0;
global qa_layout=0;
global qa_rows=0;
global qa_raw=0;
global qa_raw_bytes=0;
global qa_width=0;
global qa_height=0;
global qa_events=0;
global qa_data=0;
global qa_fixture=0;
global qa_extra=0;
global qa_app=0;
global qa_capture=0;
global qa_multi=0;

fn qa_pixels(path,w,h){
    // Keep only the most recent capture across a series of full-screen replays.
    let size=w*h*4;h_assert(size>0 && qa_size(path)==size,h_cat("Unexpected RGBA dimensions in ",path));
    if qa_raw{syscall(11,qa_raw,qa_raw_bytes,0,0,0,0);}
    let fd=syscall(2,path,0x80000,0,0,0,0);
    qa_raw=syscall(9,0,size,1,2,fd,0);h_close(fd);qa_raw_bytes=size;
    h_assert(qa_raw>0,"Cannot map renderer capture");return qa_raw;
}
fn qa_png(path,raw,w,h){
    let ctx=image_context();h_assert(ctx,"Image codecs unavailable");
    let view=h_take(48);store64(view,w);store64(view+8,h);store64(view+16,w*4);
    store64(view+24,raw);store64(view+32,w*h*4);store64(view+40,1);
    let blob=image_encode_png(ctx,view);h_assert(blob,image_error(ctx));
    h_save_bytes(path,image_blob_data(blob),image_blob_size(blob),384);
    image_blob_free(blob);image_context_free(ctx);return 0;
}
fn qa_color(raw,w,x,y){
    let p=raw+(y*w+x)*4;return load8(p)*65536+load8(p+1)*256+load8(p+2);
}
fn qa_event(at,request){
    let row=qa_num(j_object(),"at",at);j_set(row,"request",request);
    j_push(qa_events,row);return request;
}
fn qa_action(at,key,action,id,kind){
    let event=qa_str(j_object(),"key",key);qa_str(event,"action",action);
    qa_num(event,"action_id",id);qa_str(event,"type",kind);
    let req=qa_str(j_object(),"action","event");j_set(req,"event",event);qa_event(at,req);
    return event;
}
fn qa_click_id(at,key,action,id){return qa_action(at,key,action,id,"click");}
fn qa_click(at,key,action){return qa_click_id(at,key,action,0);}
fn qa_edit(at,key,action,text){return qa_str(qa_action(at,key,action,0,"change"),"value",text);}
fn qa_submit(at,key,action,text){return qa_str(qa_action(at,key,action,0,"submit"),"value",text);}
fn qa_request(at,action){return qa_event(at,qa_str(j_object(),"action",action));}
fn qa_input(at,action){
    let req=qa_str(j_object(),"action",h_cat("native_",action));
    return qa_event(at,req);
}
fn qa_mouse(at,kind,button,x,y){
    let req=qa_input(at,"mouse");qa_num(req,"kind",kind);qa_num(req,"a",button);
    qa_num(req,"b",x);qa_num(req,"c",y);return req;
}
fn qa_tap(at,x,y){qa_mouse(at,1025,1,x,y);qa_mouse(at+20,1026,1,x,y);}
fn qa_key(at,code,modifiers){
    let req=qa_input(at,"key");qa_num(req,"code",code);qa_num(req,"modifiers",modifiers);
    return req;
}
fn qa_type(at,text){return qa_str(qa_input(at,"text"),"text",text);}
fn qa_gui(argc,argv,w,h){
    qa_begin(argc,argv);qa_headless();qa_profile(qa_dir("home"));
    qa_data=qa_dir("data");qa_fixture=qa_path("fixture.json");h_save(qa_fixture,"[]");
    qa_width=w;qa_height=h;qa_events=j_array();qa_extra=h_vec();qa_capture=qa_opt("--captures",0);
    if qa_capture{h_mkdir(qa_capture);}
    h_assert(h_exists(qa_bin("collie")),"Build the desktop package first");
}
fn qa_session(id,saved){
    let root=h_join(h_join(qa_data,"sessions"),id);h_mkdir(h_join(root,"files"));
    j_save(h_join(root,"session.json"),saved);return root;
}
fn qa_select(id){j_save(h_join(qa_data,"settings.json"),qa_str(j_object(),"current",id));}
fn qa_window(){
    let args=h_args(qa_bin("collie"),"--width",h_int(qa_width),"--height",h_int(qa_height),"--data");
    h_add(args,qa_data);
    if qa_multi{h_add(args,"--multi-chat");}
    if qa_fixture{qa_pair(args,"--fixture",qa_fixture);}
    j_save(qa_path("events.json"),qa_events);
    qa_pair(args,"--events",qa_path("events.json"));qa_pair(args,"--dump-state",qa_path("state.json"));
    qa_pair(args,"--dump-layout",qa_path("layout.json"));qa_pair(args,"--capture",qa_path("frame.rgba"));
    return qa_append(args,qa_extra);
}
fn qa_collect(name){
    qa_state=qa_load(qa_path("state.json"));qa_rows=qa_load(qa_path("layout.json"));
    // Resizes can change the capture size during a replay.
    if cj_int(qa_state,"viewport_width") && cj_int(qa_state,"viewport_height"){
        qa_width=j_n(qa_state,"viewport_width");qa_height=j_n(qa_state,"viewport_height");
    }
    qa_layout=j_object();let i=0;
    while i<j_count(qa_rows){
        let row=j_at(qa_rows,i);j_set(qa_layout,j_s(row,"key"),row);i=i+1;
    }
    qa_raw=qa_pixels(qa_path("frame.rgba"),qa_width,qa_height);
    if qa_capture{qa_png(h_join(qa_capture,h_cat(name,".png")),qa_raw,qa_width,qa_height);}
    qa_events=j_array();return qa_state;
}
fn qa_replay(name,frames){
    let args=qa_window();h_add(args,"--hidden");
    if frames>0{qa_pair(args,"--frames",h_int(frames));}else{qa_pair(args,"--run-ms",h_int(-frames));}
    qa_app=h_ok(args);return qa_collect(name);
}
fn qa_box(key){return j_need(qa_layout,key);}
fn qa_visible(key){return j_get(qa_layout,key)!=0;}
fn qa_count(prefix){
    let n=0;let i=0;
    while i<j_count(qa_rows){if h_starts(j_s(j_at(qa_rows,i),"key"),prefix){n=n+1;}i=i+1;}
    return n;
}
fn qa_shows(keys){
    let list=qa_words(keys);let i=0;
    while i<h_count(list){let key=h_at(list,i);h_assert(qa_visible(key),h_cat("Expected visible ",key));i=i+1;}
}
fn qa_hides(keys){
    let list=qa_words(keys);let i=0;
    while i<h_count(list){let key=h_at(list,i);h_assert(!qa_visible(key),h_cat("Unexpected visible ",key));i=i+1;}
}
fn qa_focused(key){h_assert(c_flag(qa_box(key),"focused"),h_cat("Expected focus in ",key));}
fn qa_draft(text){h_assert(qa_is(qa_state,"draft",text),h_cat("Expected draft ",text));}
fn qa_nav(draft){return j_set(j_object(),"navigation",qa_str(qa_str(j_object(),"page","chat"),"draft",draft));}
fn qa_card(kind,text){return qa_str(qa_str(j_object(),"kind",kind),"text",text);}
fn qa_history(role,text){return qa_str(qa_str(j_object(),"role",role),"content",text);}
fn qa_x(key){return j_n(qa_box(key),"x");}
fn qa_y(key){return j_n(qa_box(key),"y");}
fn qa_w(key){return j_n(qa_box(key),"width");}
fn qa_h(key){return j_n(qa_box(key),"height");}
fn qa_right(key){return qa_x(key)+qa_w(key);}
fn qa_bottom(key){return qa_y(key)+qa_h(key);}
fn qa_center_x(key){return qa_x(key)+qa_w(key)/2;}
fn qa_center_y(key){return qa_y(key)+qa_h(key)/2;}
fn qa_press(at,key){return qa_tap(at,qa_center_x(key),qa_center_y(key));}
fn qa_rgb(x,y){
    h_assert(x>=0 && x<qa_width && y>=0 && y<qa_height,"Pixel outside capture");
    return qa_color(qa_raw,qa_width,x,y);
}

fn qa_motion(at,x,y,dx,dy){return qa_num(qa_mouse(at,1024,x,y,dx),"d",dy);}
fn qa_move(at,x,y){return qa_motion(at,x,y,0,0);}
fn qa_wheel(at,x,y){return qa_mouse(at,1027,x,y,0);}
fn qa_resize(at,w,h){return qa_num(qa_num(qa_input(at,"resize"),"width",w),"height",h);}
fn qa_alias(prefix){
    let i=0;while i<j_count(qa_rows){
        let row=j_at(qa_rows,i);let key=j_s(row,"key");
        if h_starts(key,prefix){j_set(qa_layout,key+h_len(prefix),row);}
        i=i+1;
    }
}
fn qa_panel(id){return h_cat3("chat-panel-",h_int(id),"::");}
fn qa_active(){let id=cj_int(qa_state,"chat_active");if id>1{qa_alias(qa_panel(id));}}
fn qa_colors(x,y,w,h,limit){
    let mark=h_mark();let palette=h_take(limit*8);let count=0;let row=0;
    while row<h && count<limit{
        let col=0;while col<w && count<limit{
            let value=qa_rgb(x+col,y+row);let i=0;
            while i<count && load64(palette+i*8)!=value{i=i+1;}
            if i==count{store64(palette+i*8,value);count=count+1;}col=col+1;
        }
        row=row+1;
    }
    h_reset(mark);return count;
}
fn qa_painted(key){return qa_colors(qa_x(key),qa_y(key),qa_w(key),qa_h(key),2)>1;}
fn qa_repeat(text,n){
    let len=h_len(text);let buf=h_take(len*n+1);let i=0;
    while i<n{h_copy(buf+len*i,text,len);i=i+1;}store8(buf+len*n,0);return buf;
}
fn qa_chat_session(id,messages,cards){
    let data=c_json("{\"navigation\":{\"workspace_mode\":1,\"page\":\"chat\"}}");
    j_set(data,"messages",messages);j_set(data,"archive",messages);j_set(data,"cards",cards);return qa_session(id,data);
}

fn qa_solid(path,w,h,color){
    let mark=h_mark();let raw=h_take(w*h*4);let pixel=(color>>16)|(color&0xff00)|((color&255)<<16)|0xff000000;
    let i=0;while i+1<w*h{store64(raw+i*4,pixel|(pixel<<32));i=i+2;}
    if i<w*h{let p=raw+i*4;store8(p,pixel);store8(p+1,pixel>>8);store8(p+2,pixel>>16);store8(p+3,255);}
    qa_png(path,raw,w,h);h_reset(mark);
}
