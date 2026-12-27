// Compare four-byte-per-pixel Android or container display samples.
// The first three bytes contain the same color channels in both frames.
// Also called on Android's capture thread. Keep this allocation- and state-free.
// Reject stale coordinate actions after a broad screen change or a smaller
// change inside the target. Re-observe rather than relocate the gesture.
fn phone_near(a,b,tolerance){return a-b<tolerance && b-a<tolerance;}
fn phone_same_rgb(p,r,g,b,d){
    return phone_near(load8(p),r,d) && phone_near(load8(p+1),g,d) && phone_near(load8(p+2),b,d);
}
fn screen_changed(old,now,stride,x,y,w,h,step,percent){
    let different=0;let total=0;let row=y;
    while row<y+h{
        let col=x;while col<x+w{
            let at=(row*stride+col)*4;let p=old+at;
            if !phone_same_rgb(now+at,load8(p),load8(p+1),load8(p+2),30){different=different+1;}
            total=total+1;col=col+step;
        }
        row=row+step;
    }
    return different*100>=percent*total;
}
fn screen_stale(old,now,width,height,x,y){
    if screen_changed(old,now,width,0,0,width,height,4,15){return 1;}
    if x<0{return 0;}
    return screen_patch_changed(old,now,width,height,x,y);
}
fn screen_patch_changed(old,now,width,height,x,y){
    // Keep an entire target patch even for controls next to the bezel.
    if x<24{x=24;}if x>width-24{x=width-24;}if y<24{y=24;}if y>height-24{y=height-24;}
    return screen_changed(old,now,width,x-24,y-24,48,48,1,10);
}
fn phone_stale(old,now,x,y){return screen_stale(old,now,540,960,x,y);}
fn phone_changed(old,now,x,y,w,h,step,percent){return screen_changed(old,now,540,x,y,w,h,step,percent);}
fn phone_touch_stale(old,now,x1,y1,x2,y2){
    if x1<0 || x1>=540 || y1<0 || y1>=960 || x2<0 || x2>=540 || y2<0 || y2>=960{return 1;}
    if phone_stale(old,now,x1,y1){return 1;}
    if x1==x2 && y1==y2{return 0;}
    return screen_patch_changed(old,now,540,960,x2,y2);
}
