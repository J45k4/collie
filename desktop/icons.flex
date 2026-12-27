// The toolbar and app glyphs share a 24-unit grid, with positions in tenths.
// The first three have editable SVG counterparts. Native Flexscript
// strokes at 4x the 96px resource size, then uses the image area filter for AA.
import "../flexscript/libs/image.flex";
import "drawables.flex";
fn ci_point(image,x,y,color){bytes_store32(image_pixels(image)+(y*384+x)*4,color);return 0;}
fn ci_line(image,x0,y0,x1,y1,color){
    let ax=x0*256/10;let ay=y0*256/10;let bx=x1*256/10;let by=y1*256/10;let radius=230;
    let left=ax;let right=bx;let top=ay;let bottom=by;
    if bx<left{left=bx;}if ax>right{right=ax;}if by<top{top=by;}if ay>bottom{bottom=ay;}
    left=(left-radius)/16;right=(right+radius+15)/16;top=(top-radius)/16;bottom=(bottom+radius+15)/16;
    if left<0{left=0;}if top<0{top=0;}if right>384{right=384;}if bottom>384{bottom=384;}
    let vx=bx-ax;let vy=by-ay;let length=vx*vx+vy*vy;let y=top;
    while y<bottom{let x=left;while x<right{let dx=x*16+8-ax;let dy=y*16+8-ay;let dot=dx*vx+dy*vy;let inside=0;
        if dot<=0{inside=dx*dx+dy*dy<=radius*radius;}else if dot>=length{dx=x*16+8-bx;dy=y*16+8-by;inside=dx*dx+dy*dy<=radius*radius;}
        else{let cross=dx*vy-dy*vx;inside=cross*cross<=radius*radius*length;}
        if inside{ci_point(image,x,y,color);}x=x+1;
    }y=y+1;}return 0;
}
// Quadrants: 0 all, 1 NE, 2 SE, 3 SW, 4 NW.
fn ci_arc(image,cx,cy,r,quadrant,color){
    cx=cx*256/10;cy=cy*256/10;r=r*256/10;let outer=r+230;let inner=r-230;if inner<0{inner=0;}
    let left=(cx-outer)/16;let right=(cx+outer+15)/16;let top=(cy-outer)/16;let bottom=(cy+outer+15)/16;
    if left<0{left=0;}if top<0{top=0;}if right>384{right=384;}if bottom>384{bottom=384;}
    let y=top;while y<bottom{let x=left;while x<right{let dx=x*16+8-cx;let dy=y*16+8-cy;let distance=dx*dx+dy*dy;
        let valid=distance>=inner*inner && distance<=outer*outer;
        if quadrant==1{valid=valid && dx>=0 && dy<=0;}else if quadrant==2{valid=valid && dx>=0 && dy>=0;}else if quadrant==3{valid=valid && dx<=0 && dy>=0;}else if quadrant==4{valid=valid && dx<=0 && dy<=0;}
        if valid{ci_point(image,x,y,color);}x=x+1;
    }y=y+1;}return 0;
}
// A semicolon ends a point and a vertical bar starts a separate stroke.
fn ci_path(image,points,color){
    let at=0;let px=-1;let py=0;
    while load8(points+at){
        if load8(points+at)==124{at=at+1;px=-1;}
        let x=0;while load8(points+at)>=48 && load8(points+at)<=57{x=x*10+load8(points+at)-48;at=at+1;}
        h_assert(load8(points+at)==44 && x<=240,"Invalid icon x");at=at+1;
        let y=0;while load8(points+at)>=48 && load8(points+at)<=57{y=y*10+load8(points+at)-48;at=at+1;}
        h_assert(load8(points+at)==59 && y<=240,"Invalid icon y");at=at+1;
        if px>=0{ci_line(image,px,py,x,y,color);}px=x;py=y;
    }
    return 0;
}
fn ci_symbol(image,name){
    let ink=0xfff3f6f7;let green=0xffa7edc4;let grey=0xffc7b9ac;let dark=0xff1a1711;
    if h_equal(name,"menu"){return ci_path(image,"30,52;210,52;|30,120;210,120;|30,188;210,188;",ink);}
    if h_equal(name,"collapse"){return ci_path(image,"110,55;45,120;110,185;|194,55;129,120;194,185;",ink);}
    if h_equal(name,"reply"){return ci_path(image,"32,55;32,115;44,136;67,145;203,145;|155,97;203,145;155,193;",green);}
    if h_equal(name,"turn"){return ci_path(image,"38,48;38,119;44,136;64,145;199,145;|152,98;199,145;152,192;",ink);}
    if h_equal(name,"folder"){return ci_path(image,"24,65;30,49;44,44;93,44;116,68;196,68;212,74;217,89;217,179;211,194;196,199;44,199;29,193;24,179;24,65;",ink);}
    if h_equal(name,"workers"){
        ci_arc(image,67,92,28,4,ink);ci_arc(image,173,92,28,1,ink);
        ci_arc(image,67,168,28,3,ink);ci_arc(image,173,168,28,2,ink);
        return ci_path(image,"67,64;173,64;|201,92;201,168;|173,196;67,196;|39,168;39,92;|120,64;120,28;92,28;|13,115;13,147;|227,115;227,147;|91,118;91,142;|149,118;149,142;",ink);
    }
    if h_equal(name,"terminal"){return ci_path(image,"29,49;100,120;29,191;|117,193;213,193;",green);}
    if h_equal(name,"search"){ci_arc(image,104,104,69,0,grey);return ci_line(image,155,155,211,211,grey);}
    if h_equal(name,"threads"){
        // Two overlapping bubbles distinguish the thread browser from Reply.
        ci_arc(image,38,53,19,4,ink);ci_arc(image,140,53,19,1,ink);
        ci_arc(image,140,118,19,2,ink);ci_arc(image,38,118,19,3,ink);
        ci_path(image,"38,34;140,34;|159,53;159,118;|140,137;88,137;56,167;56,137;38,137;|19,118;19,53;",ink);
        ci_arc(image,203,105,19,1,ink);ci_arc(image,203,164,19,2,ink);
        ci_arc(image,110,164,19,3,ink);
        return ci_path(image,"159,86;203,86;|222,105;222,164;|203,183;190,183;190,213;157,183;110,183;|91,164;91,137;",ink);
    }
    if h_equal(name,"close"){return ci_path(image,"52,52;188,188;|52,188;188,52;",ink);}
    if h_equal(name,"plus"){return ci_path(image,"24,120;216,120;|120,24;120,216;",green);}
    if h_equal(name,"arrow"){return ci_path(image,"120,205;120,35;|46,109;120,35;194,109;",dark);}
    if h_equal(name,"pin"){return ci_path(image,"64,28;176,28;164,55;170,115;202,149;38,149;70,115;76,55;64,28;|120,150;120,218;",ink);}
    if h_equal(name,"chevron"){return ci_path(image,"87,47;160,120;87,193;",ink);}
    if h_equal(name,"expand"){return ci_path(image,"134,35;205,35;205,106;|205,35;141,99;|35,134;35,205;106,205;|35,205;99,141;",ink);}
    if h_equal(name,"resize"){return ci_path(image,"52,186;186,52;|118,186;186,118;|184,186;186,184;",grey);}
    if h_equal(name,"restart"){
        ci_arc(image,120,120,82,1,ink);ci_arc(image,120,120,82,2,ink);ci_arc(image,120,120,82,3,ink);
        return ci_path(image,"120,38;57,38;|91,7;57,38;91,70;",ink);
    }
    if h_equal(name,"pause"){return ci_path(image,"81,45;81,195;|159,45;159,195;",dark);}
    if h_equal(name,"play"){return ci_path(image,"61,38;190,120;61,202;61,38;",dark);}
    if h_equal(name,"pointer"){return ci_path(image,"33,22;208,120;133,133;189,198;159,220;104,151;72,213;33,22;",dark);}
    h_assert(0,h_cat("Missing icon ",name));return 0;
}
fn ci_icon(c,kind){
    let image=image_create(c,384,384,1);if !image{return 0;}let color=0xffaee3c5;
    if kind==0{
        ci_line(image,210,60,210,140,color);ci_arc(image,180,140,30,2,color);ci_line(image,180,170,80,170,color);
        ci_line(image,80,170,30,210,color);ci_line(image,30,210,30,60,color);ci_arc(image,60,60,30,4,color);
        ci_line(image,60,30,180,30,color);ci_arc(image,180,60,30,1,color);ci_line(image,120,70,120,130,color);ci_line(image,90,100,150,100,color);
    }else if kind==1{
        ci_arc(image,50,70,20,4,color);ci_line(image,50,50,90,50,color);ci_line(image,90,50,110,70,color);ci_line(image,110,70,190,70,color);
        ci_arc(image,190,90,20,1,color);ci_line(image,210,90,210,180,color);ci_arc(image,190,180,20,2,color);
        ci_line(image,190,200,50,200,color);ci_arc(image,50,180,20,3,color);ci_line(image,30,180,30,70,color);
        ci_line(image,120,100,120,160,color);ci_line(image,90,130,150,130,color);
    }else if kind==2{
        color=0xfff3f6f7;let points="100,30;140,30;147,56;163,65;189,58;209,92;190,111;190,129;209,148;189,182;163,175;147,184;140,210;100,210;93,184;77,175;51,182;31,148;50,129;50,111;31,92;51,58;77,65;93,56;100,30;";
        ci_path(image,points,color);
        ci_arc(image,120,120,30,0,color);
    }else{ci_symbol(image,j_value(j_at(collie_icons(),kind)));}
    // Prefilter at twice the display size. A single bilinear sample from
    // a 96px texture would skip parts of the thin diagonal strokes.
    let px=24;
    if kind<2{px=48;}else if kind==2{px=27;}else if kind==3 || kind==4 || kind==12{px=25;}
    else if kind==5{px=22;}else if kind==6 || kind==10{px=21;}else if kind==7 || kind==8{px=23;}
    else if kind==13{px=26;}else if kind==16{px=19;}
    let out=image_resize(c,image,px*2,px*2);image_free(image);return out;
}
