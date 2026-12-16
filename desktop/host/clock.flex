// Local desktop alerts belong to the desktop data folder, independent of
// the current conversation. Keep wall-clock deadlines across app restarts.
import "chats.flex";
import "clock-time.flex";
global sc_next_due=0;
global sc_next_check=0;
fn sc_path(){return h_join(sv_s("data"),"mini-clocks.json");}
fn sc_index(rows){
    sc_next_due=0;
    let i=0;while i<j_count(rows){
        let item=j_at(rows,i);let due=cj_int(item,"due");
        if !cj_int(item,"fired") && due>0 && (!sc_next_due || due<sc_next_due){sc_next_due=due;}
        i=i+1;
    }
    return 0;
}
fn sc_open(){
    let rows=sh_read_json(sc_path(),j_array(),262144);
    if !rows || j_kind(rows)!=3{return sh_fail("Cannot read saved alarms and timers");}
    j_set(sv,"clocks",rows);return sc_index(rows);
}
fn sc_save(rows,show){
    let text=j_dump(rows);if !sh_atomic(sc_path(),text,h_len(text)){return 0;}
    j_set(sv,"clocks",rows);sc_index(rows);scm_publish();
    let data=j_object();j_set(data,"clocks",rows);
    if show{sh_n(data,"clock_hidden",0);}
    sv_update(data);return 1;
}
fn sc_change(command){
    let rows=sv_get("clocks");let next=j_array();let remove=h_equal(cj_text(command,"kind"),"remove_clock");
    if !rows || j_kind(rows)!=3{return sh_fail("Saved clocks are unavailable");}
    if !remove{
        if j_count(rows)>=32{return sh_fail("Dismiss a clock before adding another.");}
        let now=sh_clock();let seconds=cj_int(command,"seconds");let due=0;
        if seconds{
            if seconds<1 || seconds>86400{return sh_fail("Choose a timer between one second and 24 hours.");}
            due=now+seconds*1000;
        }else{
            let hour=cj_int(command,"hour");let minute=cj_int(command,"minute");let day=cj_int(command,"day");
            if !cj_get(command,"hour") || !cj_get(command,"minute") || hour<0 || hour>23 || minute<0 || minute>59 || day<0 || day>2{return sh_fail("Choose a valid local time.");}
            due=sc_local_due(now,hour,minute,day);if !due{return 0;}
        }
        let id=now;if j_count(rows) && id<=cj_int(j_at(rows,0),"id"){id=cj_int(j_at(rows,0),"id")+1;}
        let item=j_object();sh_n(item,"id",id);sh_n(item,"due",due);sh_n(item,"seconds",seconds);
        let tm=sc_time(due/1000);if !tm{return sh_fail("Local date unavailable");}
        sh_s(item,"date",sc_date(tm));let text=cj_text(command,"text");
        if h_len(text)<=160{sh_s(item,"request",text);sh_s(item,"session",scm_id());}j_push(next,item);
    }
    let i=0;while i<j_count(rows){
        let item=j_at(rows,i);if !remove || cj_int(item,"id")!=cj_int(command,"id"){j_push(next,item);}i=i+1;
    }
    return sc_save(next,!remove);
}
fn sc_alert(timer){
    let title="Collie · Alarm";if timer{title="Collie · Timer finished";}
    // No shell or user-controlled arguments. The visible card works even
    // without a running desktop notification service or a sound theme.
    let prior=se;
    if !syscall(21,"/usr/bin/notify-send",1,0,0,0,0){sv_run_process(h_args("/usr/bin/notify-send","-a","Collie","-u","critical",title),0,1500);}
    if !syscall(21,"/usr/bin/canberra-gtk-play",1,0,0,0,0){sv_run_process(h_args("/usr/bin/canberra-gtk-play","-i","alarm-clock-elapsed",0,0,0),0,4000);}
    se=prior;return 0;
}
fn sc_poll(automated){
    if !sc_next_due || net_now()<sc_next_check{return 0;}
    sc_next_check=net_now()+200;let now=sh_clock();if now<sc_next_due{return 0;}
    let rows=sv_get("clocks");let next=j_array();let i=0;let timer=1;let changed=0;
    while i<j_count(rows){
        let item=j_at(rows,i);
        if !cj_int(item,"fired") && cj_int(item,"due")>0 && cj_int(item,"due")<=now{
            item=sh_copy(item);sh_b(item,"fired",1);changed=1;
            if !cj_int(item,"seconds"){timer=0;}
        }
        j_push(next,item);i=i+1;
    }
    if !changed{return sc_index(rows);}
    if !sc_save(next,1){sc_next_check=net_now()+5000;return 0;}
    if !automated{sc_alert(timer);}return 1;
}
