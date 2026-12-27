// Pixel checks for the dedicated 540x960 Pixel lab only. These are fixture
// preconditions, not app identification or permission to operate a real phone.
import "../../flexscript/libs/image.flex";

import "../../desktop/phone/observe.flex";

// On this fixture each rank is a 16px-tall number in the left gutter.
// Find complete numbers, skipping the orange header and cut-off fragments.
// Compare the whole first line, including the title, to every original row.
// Use the match only to score the answer. It must never choose a target.
fn bench_rank_ink(p,y){
    let x=11;while x<25{
        if load8(p+4*(540*y+x))<200{return 1;}x=x+1;
    }
    return 0;
}
fn bench_rank_y(p,start){
    let top=0;let y=start;
    while y<=923{
        if bench_rank_ink(p,y){if !top{top=y;}}
        else if top{
            if top>start && y-top>=13 && y-top<=19{return top;}
            top=0;
        }
        y=y+1;
    }
    return 0;
}
fn bench_rank(before,after){
    // The toolbar ends near y=182. Start a few pixels above its edge so
    // the first complete number can start immediately below the toolbar.
    let current=bench_rank_y(after,178);if !current{return 0;}
    let y=bench_rank_y(before,248);let index=0;let match=0;
    while y{
        index=index+1;let shift=-1;let found=0;
        while shift<=1{
            if !phone_changed(before+2160*y,after+2160*(current+shift),10,0,505,18,1,25){found=1;}
            shift=shift+1;
        }
        if found{if match{return 0;}match=index;}
        y=bench_rank_y(before,y+24);
    }
    return match;
}
// A few light/dark and color landmarks catch wrong tabs, incomplete launches
// and unexpected pages. Nothing here determines where to tap or reads ranks.
fn bench_area(p,x,y,w,h,r,g,b,tolerance,percent){
    let matched=0;let total=0;let row=y;
    while row<y+h{
        let col=x;while col<x+w{
            if phone_same_rgb(p+4*(row*540+col),r,g,b,tolerance){matched=matched+1;}
            total=total+1;col=col+2;
        }
        row=row+2;
    }
    return matched*100>=percent*total;
}
fn bench_screen(p,stage){
    if stage==1{return bench_area(p,64,412,410,238,16,16,26,18,85) &&
        bench_area(p,100,825,245,48,255,255,255,18,85);}
    if stage==2{return bench_area(p,30,420,475,190,27,28,34,16,85) &&
        bench_area(p,229,665,80,80,179,199,255,22,80);}
    if stage==3{return bench_area(p,60,318,300,72,211,214,232,13,70) &&
        bench_area(p,155,192,226,76,66,133,244,45,3);}
    if stage==4{return !bench_screen(p,3) && bench_area(p,20,98,48,122,90,145,226,78,1) &&
        bench_area(p,90,100,294,120,240,240,250,20,65);}
    let banner=bench_area(p,0,183,540,56,255,102,0,38,53);
    // Do not mistake a header or an empty background for a loaded list.
    // Two bands of ink suffice. The row identity is scored only after input.
    let top=bench_rank_y(p,248);
    if !top || !bench_rank_y(p,top+24){return 0;}
    if stage==5{return banner;}
    return stage==6 && !banner && bench_area(p,0,200,540,680,246,246,239,14,55);
}
