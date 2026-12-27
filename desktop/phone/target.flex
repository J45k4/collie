// Device selection is made by the desktop user, never by a chat or SDK request.
fn phone_target(serial,port){
    if !serial || !port || !h_len(serial) || h_len(serial)>96 || !h_len(port) || h_len(port)>5{return 0;}
    let i=0;
    while load8(serial+i){
        let c=load8(serial+i);i=i+1;
        if !((c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122) || c==45 || c==95 || c==46){return 0;}
    }
    i=0;while load8(port+i){if load8(port+i)<48 || load8(port+i)>57{return 0;}i=i+1;}
    let n=h_number(port);return n>=1024 && n<=65535 && load8(port)!=48;
}
// Validate the record before enqueueing and again at the transport boundary.
fn phone_point(p){return p>=0 && p<(540<<10) && (p&1023)<960;}
fn phone_valid(device,op,a,b,has_text){
    if op==2{return !has_text && a>=0 && a<540 && b>=0 && b<960;}
    if op==3{return !has_text && !b && (a==1 || a== -1);}
    if op==4{return has_text && !a && !b;}
    if op==5{return !b && ((has_text && (!a || (device && a==2))) || (!has_text && a==1));}
    if op==6{return !has_text && a>=0 && ((!b && a<=2500) || (b==1 && a<=2000));}
    if !device{return 0;}
    if op==7{return !b && ((a>=1 && a<=6 && !has_text) || (a==7 && has_text));}
    return op==8 && !has_text && phone_point(a) && phone_point(b) && a!=b;
}
