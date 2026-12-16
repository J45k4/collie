import "../../desktop/host/commands.flex";
// This isolated adapter harness never starts the service task loop. The
// imported multi-chat host also references the service's shutdown hook.
fn sv_shutdown_tasks(){return 0;}
fn sv_option(argc,argv,key,fallback){return fallback;}

// The service polls its command fd while an engine operation is running.
// Replace it with a private empty pipe for direct adapter tests.
fn adapter_open(root,engine,project){
    if !sv_input{
        sv_input=alloc(8388609);let pair=h_take(8);
        h_assert(!syscall(293,pair,0x80800,0,0,0,0) && !syscall(33,load64(pair)&0xffffffff,0,0,0,0,0),"Cannot isolate host command input");
    }
    se=0;sh_libc=ffi_open("libc.so.6");sv=sh_s(j_object(),"root",root);sh_s(sv,"engine",engine);
    j_set(sv,"tasks",j_object());j_set(sv,"settings",j_object());sh_s(sv,"data",root);
    if h_len(project){
        sh_s(sv,"project_id","fixture");let row=sh_s(j_object(),"id","fixture");sh_s(row,"name",sh_leaf(project));sh_s(row,"path",project);
        j_set(sv,"projects",j_push(j_array(),row));
    }
}
