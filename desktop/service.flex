// Collie's Linux host: native Flexscript, with no interpreter runtime.
import "host/clients.flex";
global sv_arena_floor=0;
fn sv_option(argc,argv,key,fallback){let i=1;while i<argc{if h_equal(load64(argv+i*8),key){if i+1>=argc{h_die("Option needs a value");}return load64(argv+(i+1)*8);}i=i+1;}return fallback;}
fn sv_arena_bytes(){let bytes=0;let block=h_blocks;while block{bytes=bytes+load64(block+8);block=load64(block);}return bytes;}
fn sv_compact(){let root=sv;if scm_hub{root=scm_hub;}let text=j_dump(root);let n=h_len(text);let copy=alloc(n+1);h_copy(copy,text,n+1);h_reset(0);if scm_hub{scm_hub=sj_parse(copy);sv=cj_get(cj_get(scm_hub,"contexts"),cj_text(scm_hub,"active"));}else{sv=sj_parse(copy);}syscall(11,copy,n+1,0,0,0,0);h_assert(sv,"Native desktop state compaction failed");sv_arena_floor=sv_arena_bytes();return 0;}
fn sv_shutdown_tasks(){st_idle_cancel();if !sv_n("shutdown_at"){sh_n(sv,"shutdown_at",net_now()+3000);}let fields=j_value(sv_tasks());let i=0;while i<h_count(fields){let task=load64(h_at(fields,i)+8);sh_b(task,"cancelled",1);st_dispose(task);if net_now()<sv_n("shutdown_at"){let request=sv_request("failure");j_set(request,"state",cj_get(task,"state"));sh_s(request,"error","Cancelled.");sh_b(request,"cancelled",1);sh_b(request,"fixture",sv_n("fixture_enabled"));se=0;sg_ignores_cancel=1;let transition=sv_call(8,cj_int(task,"id"),request);sg_ignores_cancel=0;if transition && !cj_int(task,"id"){j_set(sv,"state",j_get(transition,"state"));}}i=i+1;}return 0;}
fn main(argc,argv){h_environment(argc,argv);
    if argc==5 && h_equal(load64(argv+8),"--approval-client"){
        return sb_adapter(h_number(load64(argv+16)),load64(argv+24),load64(argv+32));
    }
    hub_shared=argc>1 && h_equal(load64(argv+8),"--shared");
    if hub_shared{
        // The socket clients now own the lifetime, not the first launcher.
        h_assert(!syscall(157,1,0,0,0,0,0),"Cannot detach shared host");
        syscall(95,63,0,0,0,0,0);
    }
    if argc==4 && h_equal(load64(argv+8),"--launch-menu-app"){return sl_linux_helper(load64(argv+16),load64(argv+24));}let trace_ui=h_len(h_getenv("COLLIE_TRACE_UI"))>0;sh_libc=ffi_open("libc.so.6");sv=j_object();let multi=1;while multi<argc{if h_equal(load64(argv+multi*8),"--multi-chat"){sh_b(sv,"multi_chat",1);}multi=multi+1;}if !hub_shared{sv_input=alloc(8388609);syscall(72,0,4,2048,0,0,0);}let here=h_dir(h_real(load64(argv)));let datahome=h_getenv("XDG_DATA_HOME");if !datahome{datahome=h_join(h_getenv("HOME"),".local/share");}let data=sv_option(argc,argv,"--data",h_join(datahome,"collie"));h_mkdir(data);data=sh_real(data);h_assert(data,se);sh_s(sv,"data",data);let lease=syscall(2,h_join(data,"desktop.lock"),0x80042,384,0,0,0);if lease<0 || syscall(73,lease,6,0,0,0,0)<0{h_print(2,"This Collie data folder is already open\n");return 1;}sh_s(sv,"engine",sv_option(argc,argv,"--engine",h_join(here,"engine")));let packaged=h_join(here,"resources/collie/desktop");if !h_isdir(packaged){packaged=h_join(here,"../../apps/collie/desktop");}let app=sv_option(argc,argv,"--app",packaged);app=sh_real(app);h_assert(app,se);sh_s(sv,"app",app);let settings=sh_read_json(h_join(data,"settings.json"),j_object(),8388608);h_assert(settings,se);j_set(sv,"settings",settings);let fixture=sv_option(argc,argv,"--fixture",0);sh_b(sv,"fixture_enabled",fixture!=0);if fixture{let value=sh_read_json(fixture,j_array(),8388608);h_assert(value,se);j_set(sv,"fixture",value);}let auth=sv_option(argc,argv,"--auth",0);sh_b(sv,"explicit_auth",auth!=0);sh_b(sv,"account_metadata",!fixture || auth!=0);if !auth{auth=cj_text(settings,"auth_file");if !h_len(auth){auth=sa_codex_file();}}if load8(auth)!=47{auth=h_absolute(auth);}sh_s(sv,"auth_file",auth);if !sa_init(){h_print(2,se);return 1;}let projects=sh_read_json(h_join(data,"projects.json"),j_array(),1048576);if !projects || j_kind(projects)!=3{h_print(2,"Invalid project registry\n");return 1;}let i=0;while i<j_count(projects){let row=j_at(projects,i);if !sh_valid(cj_text(row,"id"),80) || !h_len(cj_text(row,"name")) || load8(cj_text(row,"path"))!=47{h_print(2,"Invalid project registry\n");return 1;}i=i+1;}j_set(sv,"projects",projects);j_set(sv,"tasks",j_object());j_set(sv,"commands",j_array());j_set(sv,"handles",j_array());j_set(sv,"login_view",j_object());j_set(sv,"state",j_object());j_set(sv,"permissions",j_object());j_set(sv,"navigation",j_object());sh_s(sv,"project_id","");let current=cj_text(settings,"current");if !sh_valid(current,80) || !h_exists(h_join(h_join(h_join(data,"sessions"),current),"session.json")){current=0;}
    let automated=fixture!=0 || sv_option(argc,argv,"--replay",0) || h_len(h_getenv("COLLIE_HEADLESS"));
    let apps=sv_option(argc,argv,"--chat-apps",0);
    if apps{
        let menu=sj_parse(apps);h_assert(menu && j_kind(menu)==4,"Invalid application menu");
        j_set(sv,"launch_apps",menu);
        sh_b(sv,"linux_apps",!automated && h_equal(sv_option(argc,argv,"--linux-apps",""),"1"));
    }
    box_init(argc,argv,automated);
    if hub_shared{box_init_shared(automated);}
    sb_init(here,sv_option(argc,argv,"--admin-fd",0),sv_option(argc,argv,"--approvals",""),automated);
    if !sc_open(){h_print(2,h_cat(se,"\n"));se=0;}
    if !sv_open(current,0){h_print(2,se);h_print(2,"\n");return 1;}
    if sv_n("multi_chat"){scm_init();}
    if hub_shared{hub_listen(here,fixture,sv_option(argc,argv,"--auth",0));}
    sv_compact();sv_idle_poll=alloc(24);let frame=0;
    while !sv_eof{
        if hub_shared{hub_cycle();}
        sv_poll_input();if !sv_eof{box_tick();sb_tick();sc_poll(automated);}cn_pump();ct_poll();
        let queue=scm_queue();
        if j_count(queue){
            let command=j_at(queue,0);let rest=j_array();i=1;
            while i<j_count(queue){j_push(rest,j_at(queue,i));i=i+1;}
            if scm_hub{j_set(scm_hub,"commands",rest);}else{j_set(sv,"commands",rest);}
            se=0;let trace_start=0;if trace_ui{trace_start=net_now();}
            if hub_shared{hub_dispatch(command);}else if scm_hub{scm_dispatch(command);}else{sv_command(command);}
            if trace_ui{h_print(2,h_cat3("HOST ",cj_text(command,"kind"),h_cat3(" ms=",h_int(net_now()-trace_start),"\n")));}
            if se{sv_notice(se);se=0;}
        }
        if hub_shared{mr_tick();}
        if scm_hub{scm_step();}else{sv_step();}
        // Bound temporary memory by actual arena growth. Even polls without
        // new input can allocate, and no subsequent command is guaranteed.
        frame=frame+1;
        if frame%32==0 && sv_arena_bytes()>sv_arena_floor+8388608{sv_compact();}
        let idle=scm_idle(sv);if scm_hub{idle=!scm_busy();}
        if idle && !mr_busy() && !sv_eof && !j_count(scm_queue()){
            store64(sv_idle_poll,1<<32);let delay=50;if bx_proc(bx_current()){delay=15;}if hub_shared{hub_wait(delay);}else{syscall(7,sv_idle_poll,1,delay,0,0,0);}
        }else if !sv_eof{h_sleep(2);}
    }
    if hub_shared{hub_close();}
    box_stop();ct_shutdown();if scm_hub{scm_shutdown();}else{sl_cancel(0);sv_shutdown_tasks();}sp_close(0,0);se=0;sv_save();cn_shutdown();si_shutdown();h_close(lease);if sv_input{syscall(11,sv_input,8388609,0,0,0,0);}return 0;
}
