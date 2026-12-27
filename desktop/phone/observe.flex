// Local observations for 540 x 960 RGBA Android frames. A readiness hint
// can shorten a wait. It can never authorize an input or prove success.
import "../../flexscript/scripts/lib/host.flex";
import "../../lib/phone-guard.flex";

// Keep the pre-action view and the previous sample as 90 x 150 grayscale
// thumbnails. Skip the status and navigation bars. No full frame history.
fn phone_watch(){return h_zero(h_take(27016),27016);}
fn phone_gray(p){return (load8(p)+2*load8(p+1)+load8(p+2))>>2;}
fn phone_watch_begin(w,p){
    store64(w,0);store64(w+8,0);
    let at=w+16;let y=33;
    while y<930{
        let x=3;while x<540{
            store8(at,phone_gray(p+4*(y*540+x)));at=at+1;x=x+6;
        }
        y=y+6;
    }
    return 0;
}
// Accept two detailed, changed views separated by at least 100 ms of
// stability. For animated content require three such views over >=400 ms.
fn phone_watch_frame(w,p,now){
    let before=w+16;let last=before+13500;let since=load64(w);let prev=load64(w+8);
    let diff=0;let motion=0;let edges=0;let y=33;let i=0;
    while y<930{
        let x=3;
        while x<540{
            let v=phone_gray(p+4*(y*540+x));
            if !phone_near(v,load8(before+i),24){diff=diff+1;}
            if since && !phone_near(v,load8(last+i),20){motion=motion+1;}
            if (x>3 && !phone_near(v,load8(last+i-1),32)) ||
                (i>=90 && !phone_near(v,load8(last+i-90),32)){edges=edges+1;}
            store8(last+i,v);i=i+1;x=x+6;
        }
        y=y+6;
    }
    // A changed but nearly blank frame, or a return to the original screen,
    // breaks the sequence. Do not wake on a spinner or the clock alone.
    if diff<405 || edges<135{store64(w,0);store64(w+8,0);return 0;}
    let tick=now+1;store64(w+8,tick);
    if !since{store64(w,tick);return 0;}
    if motion<=135 && tick-prev>=100{return 1;}
    if motion>135 && prev>since && tick-since>=400{return 2;}
    return 0;
}
// Space probes by 440 ms from the last reply so a slow window capture
// cannot push consecutive display reads together. Never sleep beyond the
// requested ceiling. A first detailed sample needs a second probe before
// it can end the wait. Reserve room for that probe and a final capture,
// in case the screen keeps moving. Capture time is outside the sleep budget.
fn phone_probe_in(watch,remaining,age){
    if remaining<=0{return 0;}
    let next=440-age;if next<0{next=0;}
    let reserve=440;if !load64(watch){reserve=880;}
    if next+reserve>=remaining{return remaining;}
    return next;
}
