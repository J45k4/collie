// Wheel and pointer replay over nested code views and the chat scrollbar.
import "lib/qa-desktop.flex";
fn scroll_seed(id,long){
    let cards=qa_one(qa_card("user","Inspect this long conversation"));
    if long{
        let code=h_buffer();let reply=h_buffer();let i=0;h_text(code,"fn main(){\n");
        let text=qa_repeat("abcdef0123456789 ",10);
        while i<42{
            if i<22{h_text(code,h_cat3("    // A wide source line ",h_int(i)," "));h_text(code,text);h_text(code,"\n");}
            if i{h_text(reply,"\n");}
            h_text(reply,h_cat3("Line ",h_int(i),": Reading the saved conversation should keep scrolling in either direction."));i=i+1;
        }
        h_text(code,"    return 0;\n}");j_push(cards,qa_card("source",h_data(code)));j_push(cards,qa_card("assistant",h_data(reply)));
    }
    let seed=c_json("{\"navigation\":{\"workspace_mode\":1,\"page\":\"chat\",\"expanded\":{\"card-thinking-0-toggle\":1,\"card-1-source-toggle\":1}}}");
    j_set(seed,"cards",cards);j_set(seed,"messages",qa_one(qa_history("user",id)));qa_session(id,seed);
}
fn scroll_open(){
    qa_select("short");qa_click(100,"desktop-session-long","desktop_open_session");qa_move(200,600,350);
}
fn scroll_run(name){
    qa_replay(name,100);qa_active();h_assert(qa_is(qa_state,"session_id","long"),"Long chat missing");
    qa_shows("card-1-source-scroll");return j_n(qa_box("chat-scroll"),"scroll_y");
}
fn scroll_up(){let i=0;while i<60{qa_wheel(250+i*10,0,1);i=i+1;}}
fn main(argc,argv){
    qa_gui(argc,argv,1280,860);qa_multi=1;scroll_seed("short",0);scroll_seed("long",1);
    scroll_open();let bottom=scroll_run("bottom");let limit=j_n(qa_box("chat-scroll"),"content_height")-qa_h("chat-scroll");
    h_assert(limit>qa_h("chat-scroll") && bottom==limit,"Initial scroll position");
    let right=qa_right("chat-scroll");let top=qa_y("chat-scroll");let edge=qa_bottom("chat-scroll");
    scroll_open();scroll_up();h_assert(scroll_run("up")==0 && !j_n(qa_box("card-1-source-scroll"),"scroll_x"),"Upward wheel trapped by code");
    qa_pass("Long chats open at the bottom and scroll up past expanded code");
    scroll_open();scroll_up();let i=0;while i<60{qa_wheel(900+i*5,0,-1);i=i+1;}
    h_assert(scroll_run("down")==limit && !j_n(qa_box("card-1-source-scroll"),"scroll_x"),"Unintended horizontal motion");
    qa_pass("Downward wheel crosses code without panning");
    scroll_open();qa_wheel(250,0,-10000);qa_wheel(250,0,1);
    h_assert(scroll_run("reverse")==limit-42,"Wheel reversal did not apply immediately");qa_pass("Reversal within one wheel burst");
    scroll_open();qa_move(230,right-12,edge-10);qa_mouse(260,1025,1,right-12,edge-10);
    qa_move(300,right+80,top-100);qa_mouse(340,1026,1,right+80,top-100);qa_move(400,right-10,top+12);
    h_assert(!scroll_run("thumb-up") && qa_rgb(right-8,top+12)==0x9eb6a5,"Thumb drag or highlight failed");
    qa_png(qa_bin("desktop-scrollbar-hover.png"),qa_raw,qa_width,qa_height);qa_pass("Scrollbar drag outside pane and near-edge hover");
    scroll_open();qa_wheel(230,0,10000);qa_move(250,right-12,top+12);qa_mouse(275,1025,1,right-12,top+12);
    qa_move(325,right+80,edge+100);qa_mouse(350,1026,1,right+80,edge+100);
    h_assert(scroll_run("thumb-down")==limit,"Thumb missed bottom");qa_pass("Drag scroll thumb to the bottom");
    qa_report("scroll");return 0;
}
