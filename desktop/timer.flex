// Render a 2x dial once per changed progress value. As for decoded images,
// the UI node owns the texture and invalidates it on source change or removal.
import "../flexscript/libs/ui/desktop.flex";
fn cd_timer_dial(state){
    let node=ud_find("timer-ring");
    if !node && cj_int(state,"chat_active"){node=ud_find(cm_key(cj_int(state,"chat_active"),"timer-ring"));}
    if !node || load64(node+160){return 0;}
    let prefix="resource:collie/ring/";let source=ud_s(node,"source");
    if !h_starts(source,prefix){return 0;}
    let value=0;let at=h_len(prefix);
    while load8(source+at)>=48 && load8(source+at)<=57 && value<1000{
        value=value*10+load8(source+at)-48;at=at+1;
    }
    // Rotate the end vector clockwise from twelve o'clock in 1/1000 turns.
    let vx=0;let vy=-1000000;let step=0;
    while step<value{
        let x=(vx*999980260-vy*6283144)/1000000000;
        vy=(vx*6283144+vy*999980260)/1000000000;vx=x;step=step+1;
    }
    let layer=gui_texture_layer(ud_window,364,364);if !layer{return 0;}
    if !gui_texture_target(ud_window,layer){gui_texture_close(layer);return 0;}
    gui_canvas_size(ud_window,0,0);gui_canvas_unclip(ud_window);gui_texture_clear(ud_window);
    let y=-182;while y<182{
        let x=-182;let start=x;let previous=0;
        while x<=182{
            let r=x*x+y*y;let color=0;
            if r>=164*164 && r<=180*180{
                let before=x*vy-y*vx>=0;color=0xff35424a;
                if value>=1000 || (value>500 && (x>=0 || before)) || (value>0 && value<=500 && x>=0 && before){color=0xffc5e3ae;}
            }
            if previous!=color{
                if previous{gui_canvas_rgba(ud_window,start+182,y+182,x-start,1,previous);}
                previous=color;start=x;
            }
            x=x+1;
        }
        y=y+1;
    }
    h_assert(gui_texture_target(ud_window,0),gui_error);
    gui_canvas_size(ud_window,gui_width(ud_window),gui_height(ud_window));
    store64(node+160,layer);store64(node+208,364);store64(node+216,364);return 0;
}
