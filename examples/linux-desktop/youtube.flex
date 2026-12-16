// Runs in Collie's Flexscript VM. All coordinates are private X screen pixels.
global observe_dialog=0;
global verify_device_only=0;
global channel=0;
global queue=0;
global queued=0;
global screen=0;
global pointer_x=0;
global pointer_y=0;
fn note(text){db_io(0,1,text,db_len(text));return 0;}
fn stop(text){note(text);note(" ");note(db_error());note("\n");return 1;}
fn short_at(p){return load8(p)+256*load8(p+1);}
fn command(op,a,b,delay){
    store64(queue+queued,op|(a<<16)|(b<<32)|(delay<<48));queued=queued+8;
    return 0;
}
fn frame(delay){
    command(4,0,0,delay);
    let r=device_write(channel,db_blob(queue,queued));if db_word(r)!=queued{return 0;}
    queued=0;let received=0;
    while received<32404{
        let part=device_read(channel,32404-received,6000);
        if db_kind(part)!=3 || !db_bytes(part){return 0;}
        if db_bytes(part)==32404{screen=db_word(part);}else{db_copy(screen+received,db_word(part),db_bytes(part));}
        received=received+db_bytes(part);
    }
    pointer_x=short_at(screen);pointer_y=short_at(screen+2);
    return 1;
}
fn move(x,y){
    let i=1;
    while i<=27{
        command(1,(pointer_x*(27-i)+x*i)/27,(pointer_y*(27-i)+y*i)/27,22);
        i=i+1;
    }
    return frame(80) && pointer_x==x && pointer_y==y;
}
fn click(){return command(2,1,0,150);}
fn type_text(text){
    let i=0;
    while load8(text+i){command(3,load8(text+i),0,99);i=i+1;}
    return 0;
}
fn pixel(x,y){return load8(screen+4+y/4*240+x/4);}
fn reds(x,y,w,h){
    let count=0;let row=0;
    while row<h{
        let col=0;while col<w{
            let c=pixel(x+col,y+row);
            if (c&224)>=160 && (c&28)<12 && (c&3)<2{count=count+1;}
            col=col+4;
        }
        row=row+4;
    }
    return count;
}
fn two_buttons(){
    let x=0;let dark=0;
    while x<48{
        if pixel(456+x,408)<80 && pixel(550+x,408)<80{dark=dark+1;}
        x=x+4;
    }
    return dark>=9 && pixel(529,412)==255 && pixel(420,412)==255 && pixel(621,412)==255;
}
fn home(){
    return reds(48,76,48,40)>5 && pixel(832,252)==255 && reds(220,92,44,36)<3;
}
fn check_choice(){
    // The local-only replay needs no observer. In live mode the model must
    // also identify the visible controls in order before we can proceed.
    if !observe_dialog{return 1;}
    progress("Astra is reading the buttons in the live stream");
    let i=0;
    while i<28{
        command(5,0,0,890);
        if db_word(device_write(channel,db_blob(queue,queued)))!=queued{return 0;}
        queued=0;let response=device_read(channel,1,3000);if db_bytes(response)!=1{return 0;}
        let decision=load8(db_word(response));if decision==1{return 1;}if decision!=0{return 0;}
        i=i+1;
    }
    return 0;
}
fn main(){
    let key=fs_read("desktop.key",0,34);
    if db_bytes(key)!=34{return stop("No desktop capability.");}
    let connection=net_tcp_connect("default","127.0.0.1",short_at(db_word(key)+32),3000);
    if !connection{return stop("Cannot connect.");}
    channel=db_word(connection);
    if db_word(device_write(channel,db_blob(db_word(key),32)))!=32{return stop("Cannot pair.");}
    queue=alloc(16384);screen=alloc(32404);
    if !frame(100){return stop("Cannot see screen.");}
    if verify_device_only{
        if !move(274,191){return stop("Pointer did not reach its target.");}
        note("Verified the desktop pointer");return 0;
    }

    progress("Looking at the Linux desktop");
    note("Read the Linux desktop.\n");
    if reds(8,500,40,36)<5 || pixel(20,520)==pixel(480,240){return stop("Missing taskbar.");}
    if !move(26,518){return stop("Pointer did not reach Firefox.");}
    click();if !frame(900){return stop("Missing first browser frame.");}
    let tries=0;
    while tries<15 && (pixel(512,44)!=255 || reds(392,212,80,100)<3){
        if !frame(270){return stop("No browser frame.");}
        tries=tries+1;
    }
    if tries>=15{return stop("Firefox did not open.");}

    progress("Typing in Firefox");
    note("Clicked Firefox.\n");
    if !move(338,53){return stop("Missing address bar.");}
    let before=pixel(420,92);
    click();type_text("www.youtube.com");
    if !frame(560){return stop("No typing feedback.");}

    if pixel(420,92)==before{return stop("No address bar response.");}
    note("Typed www.youtube.com.\n");
    command(3,65293,0,20);if !frame(1600){return stop("No navigation frame.");}
    tries=0;
    while !home() && reds(220,92,44,36)<5 && tries<6{
        if !frame(430){return stop("Missing YouTube frame.");}
        tries=tries+1;
    }

    if reds(220,92,44,36)>4 && pixel(832,252)!=255{
        progress("Checking the cookie options");
        if !move(465,330){return stop("Cannot reach the dialog.");}
        let i=0;
        while i<6{command(2,5,0,81);i=i+1;}
        if !frame(650){return stop("No dialog frame.");}

        // In the fresh en-US profile, only click the left Reject all button
        // after verifying the dialog logo, dimmed backdrop and both buttons.
        if !two_buttons(){return stop("Unknown cookie dialog. No selection made.");}
        if !check_choice(){return stop("Could not confirm the left button. No selection made.");}
        if !frame(100) || !two_buttons() || !move(478,417) || !two_buttons(){return stop("Cookie dialog changed.");}
        click();if !frame(1500){return stop("Missing home page.");}
        note("Declined optional cookies in the temporary profile.\n");
    }

    tries=0;
    while !home() && tries<4{
        if !frame(420){return stop("Lost YouTube frame.");}
        tries=tries+1;
    }
    if !home() || !frame(560) || !home(){return stop("Could not verify the YouTube home screen.");}
    note("Verified the YouTube logo and unobstructed home screen.\n");
    device_close(channel);
    return 0;
}
