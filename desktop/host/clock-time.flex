import "system.flex";
fn sc_time(seconds){
    if !sh_libc{sh_libc=ffi_open("libc.so.6");}
    let time=h_take(8);store64(time,seconds);
    let tm=h_zero(h_take(64),64);
    if !ffi_call(ffi_symbol(sh_libc,"localtime_r"),time,tm,0,0,0,0){return 0;}return tm;
}
fn sc_local_label(format){
    let tm=sc_time(sh_clock()/1000);if !tm{return "";}
    let label=h_take(24);
    if !ffi_call(ffi_symbol(sh_libc,"strftime"),label,24,format,tm,0,0){return "";}
    return label;
}
fn sc_utc_offset(){
    let tm=sc_time(sh_clock()/1000);if !tm{return 999999;}
    return load64(tm+40);
}
fn sc_date(tm){
    let label=h_take(96);
    if !ffi_call(ffi_symbol(sh_libc,"strftime"),label,96,"%a %d %b · %H:%M",tm,0,0){return "";}
    return label;
}
// On Linux struct tm begins with nine signed 32-bit fields. Resolve the
// requested local date in both DST modes and round-trip the clock fields.
// Reject a skipped or repeated time instead of guessing an offset.
fn sc_local_due(now,hour,minute,day){
    let tm=sc_time(now/1000);if !tm{return sh_fail("Local time unavailable");}
    let current=(load64(tm+8)&0xffffffff)*60+(load64(tm+4)&0xffffffff);
    let later=hour*60+minute>current;
    if day==1 && !later{return sh_fail("That time has passed today. Choose a future time.");}
    if day==2 || (!day && !later){
        // Normalize the date at noon so month and year boundaries work too.
        store64(tm,0);store64(tm+8,12+(((load64(tm+12)&0xffffffff)+1)<<32));
        store64(tm+32,0xffffffff);
        if ffi_call(ffi_symbol(sh_libc,"mktime"),tm,0,0,0,0,0)<0{return sh_fail("Local date unavailable");}
    }
    let due=0;let dst=0;
    while dst<=1{
        let trial=h_take(64);h_copy(trial,tm,64);
        store64(trial,minute<<32);store64(trial+8,hour|((load64(tm+12)&0xffffffff)<<32));store64(trial+32,dst);
        let candidate=ffi_call(ffi_symbol(sh_libc,"mktime"),trial,0,0,0,0,0);
        if candidate>0 && load64(trial)==(minute<<32) && (load64(trial+8)&0xffffffff)==hour && load64(trial+12)==load64(tm+12) && (load64(trial+20)&0xffffffff)==(load64(tm+20)&0xffffffff){
            if due && due!=candidate{return sh_fail("This time occurs twice when the clocks change. Choose another time.");}
            due=candidate;
        }
        dst=dst+1;
    }
    if due*1000<=now{return sh_fail("This time does not exist when the clocks change. Choose another time.");}
    return due*1000;
}
