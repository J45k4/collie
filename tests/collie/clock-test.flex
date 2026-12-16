// Run with TZ=Europe/Helsinki. Exercise libc's real time-zone database
// independently of the current wall time or a running notification service.
import "../../desktop/host/clock-time.flex";
fn check_clock(now,hour,minute,day,expected){
    se=0;
    let due=sc_local_due(now,hour,minute,day);
    h_assert(due==expected,"Local alarm resolved to the wrong time");
    h_assert((due && !se) || (!due && se),"Invalid alarm missed an error");
    return 0;
}
fn main(argc,argv){
    h_environment(argc,argv);sh_libc=ffi_open("libc.so.6");
    h_assert(h_equal(h_getenv("TZ"),"Europe/Helsinki"),"Run this test with TZ=Europe/Helsinki");
    // DST gap, repeated hour, and valid times immediately after the transitions.
    check_clock(1774713600000,3,15,0,0);
    check_clock(1774713600000,4,15,0,1774746900000);
    check_clock(1792854000000,3,15,0,0);
    check_clock(1792854000000,4,15,0,1792894500000);
    // December 31 at 16:00 local. Check next, today, and explicit tomorrow.
    check_clock(1798725600000,7,30,0,1798781400000);
    check_clock(1798725600000,7,30,1,0);
    check_clock(1798725600000,20,30,0,1798741800000);
    check_clock(1798725600000,20,30,2,1798828200000);
    h_print(1,"PASS Linux alarm dates, year rollover, past times, DST gaps and overlaps\n");
    return 0;
}
