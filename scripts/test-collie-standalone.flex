// Build and exercise the app with only the native toolchain in PATH.
import "lib/qa-desktop.flex";
import "../lib/version.flex";
fn sa_check(name){
    let path=qa_bin(name);let data=h_read(path);let size=h_file_size;
    h_assert(size>=4 && load8(data)==127 && h_bytes(data+1,"ELF",3),h_cat("Expected native executable ",name));
    h_assert(!qa_contains(data,size,"libgdk_pixbuf") && !qa_contains(data,size,"gdk_pixbuf_"),"Unexpected image loader");
}
fn main(argc,argv){
    qa_begin(argc,argv);qa_headless();qa_profile(qa_dir("home"));let commands=qa_dir("bin");let names=qa_words("cc as ld");let i=0;
    while i<h_count(names){
        let name=h_at(names,i);let path=h_executable(name);
        h_assert(load8(path)==47 && !syscall(88,path,h_join(commands,name),0,0,0,0),"Missing native compiler tools");i=i+1;
    }
    let builder=qa_path("builder");let env=h_env;h_setenv("PATH",commands);qa_out=qa_path("package");
    h_timeout=90000;h_ok(h_args(qa_cc,"desktop/build.flex","-o",builder,0,0));
    h_ok(h_args(builder,"--compiler",qa_cc,"--out",qa_out,0));
    sa_check("collie");sa_check("service-native");sa_check("container-start");sa_check("phone-device");
    let version=h_out(h_ok(h_args(qa_bin("collie"),"--version",0,0,0,0)));
    h_assert(h_equal(h_trim(version),h_cat("Collie ",collie_version())),"Packaged Collie version mismatch");
    h_assert(h_exists(qa_bin("resources/collie/desktop/icons/settings.png")),"Missing packaged icon");
    qa_pass("Compiler, assembler and linker alone suffice to package the desktop");
    qa_data=qa_dir("data");qa_fixture=qa_path("fixture.json");qa_width=1280;qa_height=860;qa_events=j_array();qa_extra=h_vec();
    j_save(qa_fixture,j_push(qa_one(qa_done_usage(qa_tool("fn main(){return 0;}","native"))),qa_done_usage(qa_message("Entirely native"))));
    qa_edit(100,"composer-draft","draft","Test native package");qa_click(160,"composer-send","send");
    let args=qa_window();h_add(args,"--hidden");qa_pair(args,"--frames","110");
    h_check(qa_wait(h_spawn(args,"",qa_work),30000),0,0);h_env=env;qa_collect("standalone");
    h_assert(!cj_int(qa_state,"busy") && qa_find(j_need(qa_state,"cards"),"text","Entirely native"),"Missing native model response");
    let saved=qa_load(h_join(qa_data,h_cat3("sessions/",j_s(qa_state,"session_id"),"/session.json")));
    let result=qa_find(j_need(saved,"cards"),"kind","result");
    h_assert(!j_n(j_need(result,"observation"),"exit_code"),"VM run failed");
    qa_pass("Packaged UI, controller, VM and chat rendering work from an unrelated directory");return 0;
}
