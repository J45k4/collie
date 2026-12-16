// Real imagen VM suspension, journal, renderer and native image adapter.
import "lib/qa-desktop.flex";
import "lib/qa-host.flex";
import "lib/qa-login.flex";
import "../tests/collie/host-adapters.flex";
global im_image=0;
global im_response=0;
fn im_response_for(path){
    let raw=h_read(path);let image=qa_str(j_object(),"b64_json",qa_b64(raw,h_file_size));
    return j_set(j_object(),"data",qa_one(image));
}
fn im_contract(){
    let root=qa_dir("contract");h_mkdir(h_join(root,"files"));
    let req=j_set(qa_str(j_object(),"action","imagegen_transport"),"auth",ql_plain("selected","image"));
    let transport=qa_engine(8,root,req);let headers=sim_headers(transport,"test-request");
    h_assert(sim_endpoint(transport) && qa_is(headers,"x-codex-imagegen-request-id","test-request") && qa_has(headers,"Authorization","Bearer synthetic.") && qa_is(headers,"Accept","application/json"),"Incorrect image transport");
    h_assert(qa_same(sim_body(j_object(),"Draw a circle"),c_json("{\"prompt\":\"Draw a circle\",\"n\":1,\"output_format\":\"png\"}")),"Wrong image request body");
    h_assert(!sim_endpoint(qa_str(transport,"url","https://example.com")),"Allowed an alternate image credential origin");
    qa_pass("Fixed Codex image endpoint, protected headers and single PNG request");
}
fn im_cmd(id,path){
    let signal=qa_str(qa_str(qa_num(j_object(),"id",1),"prompt","Draw a circle"),"path",path);
    return j_set(qa_str(j_object(),"call_id",id),"signal",signal);
}
fn im_adapter(){
    let root=qa_dir("adapter");let files=h_join(root,"files");h_mkdir(files);
    sv=qa_str(j_object(),"root",root);j_set(sv,"settings",j_object());qa_flag(sv,"fixture_enabled",1);
    let fixtures=qa_one(im_response);j_push(fixtures,j_object());j_push(fixtures,im_response);
    j_set(sv,"fixture",j_set(j_object(),"images",fixtures));sh_libc=ffi_open("libc.so.6");se=0;
    let cmd=im_cmd("first","assets/circle.png");let task=j_object();
    h_assert(sim_start(task,cmd) && sim_poll(task),"Image adapter failed");let first=j_need(task,"event");
    task=j_object();h_assert(sim_start(task,cmd) && qa_same(j_need(task,"event"),first) && sv_n("image_fixture_index")==1,"Duplicate generation during recovery");
    cmd=im_cmd("interrupted","assets/failed.png");task=j_object();
    h_assert(sim_start(task,cmd) && !sim_poll(task) && se,"Invalid provider response accepted");st_fail(task,se,0);
    task=j_object();h_assert(!sim_start(task,cmd) && se && h_has(se,"not retried"),"Uncertain request replayed");st_fail(task,se,0);
    let cancelled=im_cmd("cancelled","cancelled.png");task=j_object();h_assert(sim_start(task,cancelled),"No pending image task");
    let fd=j_n(task,"output_fd");st_fail(task,"Cancelled.",1);
    h_assert(syscall(72,fd,1,0,0,0,0)==-9 && !h_exists(h_join(files,"cancelled.png")) && cj_int(j_need(task,"event"),"cancelled"),"Cancellation left an image or open descriptor");
    qa_pass("Image recovery avoids duplicate generation, interrupted jobs stay uncertain and cancellation closes the destination");
    let outside=qa_dir("outside");
    h_assert(!syscall(88,outside,h_join(files,"escape"),0,0,0,0) && !syscall(88,h_join(outside,"not-created.png"),h_join(files,"link.png"),0,0,0,0),"Cannot create test links");
    let paths=qa_words("../outside/a.png escape/a.png link.png /a.png folder/../a.png a.jpg");let i=0;
    while i<h_count(paths){
        task=j_object();h_assert(!sim_start(task,im_cmd(h_int(i),h_at(paths,i))) && se,"Invalid output path accepted");
        st_fail(task,se,0);i=i+1;
    }
    qa_str(sv_get("settings"),"image_provider","unregistered");task=j_object();
    h_assert(!sim_start(task,cmd) && se && h_has(se,"Unknown image provider"),"Unknown provider accepted");se=0;
    h_assert(sv_n("image_fixture_index")==3 && !h_count(h_entries(outside)),"Invalid paths reached provider or escaped project");si_shutdown();
    qa_pass("Unknown providers and invalid paths fail before dispatch or external writes");
}
fn im_fixture(code,id,message,response,count){
    let outputs=j_push(qa_one(qh_tool(code,id)),qh_message(message));let images=j_array();let i=0;
    while i<count{j_push(images,response);i=i+1;}return j_set(qa_main(outputs),"images",images);
}
fn im_preview(w,h,expected){
    let saved=qh_saved();let cards=j_need(saved,"cards");let card=qa_find(cards,"kind","image");
    h_assert(card,"Missing generated image card");let image=j_need(card,"observation");
    let id=j_s(image,"image_id");let root=qh_root();
    h_assert(qa_is(image,"type","image") && j_n(image,"width")==w && j_n(image,"height")==h && h_exists(h_join(root,h_cat3("images/",id,".jpg"))),"Image preview missing");
    let result=qh_result();h_assert(!j_n(result,"exit_code") && qa_is(result,"stdout",expected),"VM did not restore heap and path after imagen");
    h_assert(h_has(j_dump(qh_packets),h_cat("preview:",id)) && !qa_present(j_get(saved,"pending_execution")),"Pending execution or missing inline preview");
    let req=j_set(j_object(),"messages",j_need(saved,"messages"));
    adapter_open(root,qa_bin("engine"),cj_text(qh_view,"project_path"));let input=sv_call(1,0,req);
    h_assert(input && h_has(j_dump(input),"data:image/jpeg;base64,"),"Missing model preview");
}
fn im_project(){
    let code="fn main(){let p=alloc(8);store64(p,73);let image=imagen(\"A blue circle\",\"assets/circle.png\");if !image{db_io(0,2,db_error(),db_len(db_error()));return 2;}db_io(0,1,db_word(image),db_bytes(image));return load64(p)-73;}";
    let answer="Created assets/circle.png";qh_test("image-project",im_fixture(code,"circle",answer,im_response,1));
    let folder=qa_dir("Native project");let file=h_join(folder,"assets/circle.png");qh_text("choose_project_folder","path",folder);qh_wait_text("project_path",folder);
    qh_text("submit","text","Generate a project image");let workers=qh_request("workers");h_assert(!h_exists(file),"Image written before tool approval");qh_decide(workers,1,0);
    let write=qh_request("files_write");h_assert(!h_exists(file),"Image written before write approval");qh_decide(write,1,0);qh_idle();qh_quiet();
    h_assert(h_equal(h_sha(file),h_sha(im_image)) && qa_is(qa_last(j_need(qh_saved(),"cards")),"text",answer),"Project image or answer mismatch");
    im_preview(64,64,"assets/circle.png");qa_data=qh_data;qh_close();qa_pass("Lazy tool and file approvals, project PNG, VM heap and chat and model previews");
    qa_replay("desktop-generated-image",45);let i=0;let preview=0;while i<j_count(qa_rows){
        if qa_suffix(j_s(j_at(qa_rows,i),"key"),"-generated-image"){preview=1;}i=i+1;
    }
    h_assert(preview,"Missing generated image in restored conversation");qa_pass("Desktop restores the generated preview");
}
fn im_journal(){
    let photo=qa_path("orange.png");qa_solid(photo,96,48,0xf28c28);
    let code="fn main(){let x=alloc(8);store64(x,77);let p=imagen(\"A tiny orange cat — 中文\\nA second line\",\"assets/cat.png\");if(!p){return 9;}db_io(0,1,db_word(p),db_bytes(p));return load64(x)-77;}";
    qh_test("image-journal",im_fixture(code,"image","Created the picture",im_response_for(photo),1));qh_permission("workers",1);qh_permission("files_write",1);
    qh_submit("Generate a picture");qh_quiet();im_preview(96,48,"assets/cat.png");let root=qh_root();
    h_assert(h_equal(h_sha(h_join(root,"files/assets/cat.png")),h_sha(photo)),"Decoded PNG mismatch");
    let path=h_join(root,"imagegen");let files=h_entries(path);h_assert(h_count(files)==1,"Unexpected journal entries");
    let record=qa_load(h_join(path,h_at(files,0)));let json="[\"codex\", \"A tiny orange cat \\u2014 \\u4e2d\\u6587\\nA second line\", \"assets/cat.png\", {\"background\": \"auto\", \"quality\": \"auto\", \"size\": \"1024x1024\"}]";
    h_assert(qa_is(record,"state","complete") && qa_is(record,"digest",h_sha_bytes(json,h_len(json))),"Incompatible journal hash");
    qh_close();qa_pass("Unicode prompts preserve existing journal hashes");
}
fn im_budget(){
    let code="fn main(){let i=0;let count=0;while i<5{if imagen(\"Circle\",\"limited.png\"){count=count+1;}i=i+1;}return count-4;}";
    qh_test("image-budget",im_fixture(code,"limited","Bounded",im_response,5));qh_permission("workers",1);qh_permission("files_write",1);qh_submit("Check the image budget");
    h_assert(!j_n(qh_result(),"exit_code") && h_count(h_entries(h_join(qh_root(),"imagegen")))==4,"Per-program image cap failed");qh_close();
    qa_pass("Per-program image budget holds across four VM suspensions");
}
fn main(argc,argv){
    qa_gui(argc,argv,1280,860);if !qa_capture{qa_capture=qa_out;}im_image=qa_path("image.png");
    let rgba=h_take(64*64*4);let i=0;while i<64*64*4{store64(rgba+i,0x80d26e3280d26e32);i=i+8;}
    qa_png(im_image,rgba,64,64);im_response=im_response_for(im_image);
    im_contract();im_adapter();im_project();im_journal();im_budget();qa_report("imagegen");return 0;
}
