// The HTTP adapter is loaded only by "collie serve".
fn web_copy_as(source,destination,mode){
    let bytes=h_read(source);let n=h_file_size;h_assert(bytes && n,h_cat("Missing web resource ",source));
    let temp=h_cat3(destination,".new-",h_int(syscall(39,0,0,0,0,0,0)));h_save_bytes(temp,bytes,n,mode);
    h_assert(syscall(82,temp,destination,0,0,0,0)==0,"Cannot replace web resource");
}
fn web_copy(source,destination){return web_copy_as(source,destination,420);}
fn web_resources(out){
    h_mkdir(h_join(out,"resources/collie/desktop"));h_mkdir(h_join(out,"licenses"));
    web_copy("flexscript/libs/unicode/LICENSE.txt",h_join(out,"licenses/Unicode.txt"));
    let web=h_join(out,"web");h_mkdir(web);
    web_copy("web/index.html",h_join(web,"index.html"));web_copy("web/app.css",h_join(web,"app.css"));
    web_copy("web/app.js",h_join(web,"app.js"));web_copy("web/format.js",h_join(web,"format.js"));
    web_copy("web/client.js",h_join(web,"client.js"));
    web_copy("android/res/drawable-nodpi/collie_face.png",h_join(web,"collie.png"));
    web_copy("android/res/drawable-nodpi/collie_lake.png",h_join(web,"lake.png"));
}

fn web_adapter(out,required){
    let temporary=h_join(out,"web-http.new");
    let args=h_args("cc","-shared","-fPIC","-std=gnu11","-O2","-Wall");
    h_add(args,"-Wextra");h_add(args,"-fstack-protector-strong");
    h_add(args,"web/transport.c");h_add(args,"-lmicrohttpd");h_add(args,"-o");h_add(args,temporary);
    let result=h_run(args);
    if h_status(result) && !required && h_has(h_err(result),"microhttpd.h: No such file"){
        h_print(2,"Skipping HTTP. Install libmicrohttpd headers to enable collie serve.\n");return 0;
    }
    h_check(result,0,0);
    h_assert(syscall(82,temporary,h_join(out,"web-http.so"),0,0,0,0)==0,"Cannot replace web adapter");
    return 1;
}
fn bf_link(path,target){
    let temp=h_cat3(path,".new-",h_int(syscall(39,0,0,0,0,0,0)));
    h_assert(!syscall(88,target,temp,0,0,0,0) && !syscall(82,temp,path,0,0,0,0),h_cat("Cannot link ",path));
}
fn bf_check_link(path,target,legacy){
    let st=h_take(144);if syscall(6,path,st,0,0,0,0)<0{return 0;}
    let link=h_take(4097);let n=syscall(89,path,link,4096,0,0,0);
    h_assert(n>0 && n<4096,h_cat("Refusing to overwrite ",path));store8(link+n,0);
    h_assert(h_equal(link,target) || (legacy && h_equal(link,legacy)),h_cat("Another installation owns ",path));
}
fn bf_install(out,streams){
    let home=h_getenv("HOME");h_assert(home && load8(home)==47,"Set HOME before installing");
    let dest=h_join(home,".local/opt/collie");let bin=h_join(home,".local/bin");
    let share=h_getenv("XDG_DATA_HOME");if !h_len(share){share=h_join(home,".local/share");}
    let units=h_join(share,"systemd/user");let unit=h_join(units,"collie-web.service");
    let app=h_join(dest,"collie");let alias=h_join(home,".local/opt/collie-web/collie-web");
    h_assert(!h_exists(dest) || h_exists(h_join(dest,"collie-desktop")),"Refusing to overwrite an unrelated install directory");
    bf_check_link(h_join(bin,"collie"),app,0);bf_check_link(h_join(bin,"collie-web"),app,alias);
    if h_exists(unit){
        h_assert(h_equal(h_read(unit),h_read("web/collie-web.service")) ||
            h_equal(h_sha(unit),"19282c7f4741435a6de8498a002013b85548fb6b82def5b76622fe6d4b6b72d9") ||
            h_equal(h_sha(unit),"561c698a97159e8d011ed8fd3f1eaab45602097c1fe78291034f579d50640416"),
            "Existing user service differs. Keep local changes in a systemd override.");
    }
    h_mkdir(dest);h_mkdir(bin);h_mkdir(units);bf_resources(dest);web_resources(dest);
    let files=h_args("service-native","broker.so","engine","ui-host","web-http.so","admin.so");
    h_add(files,"local.so");h_add(files,"collie-askpass");h_add(files,"collie-pair");h_add(files,"container-device");
    h_add(files,"container-start");h_add(files,"phone-device");
    if streams{h_add(files,"media.so");h_add(files,"collie-stream");}
    h_add(files,"collie-desktop");let i=0;
    while i<h_count(files){
        let name=h_at(files,i);web_copy_as(h_join(out,name),h_join(dest,name),448);i=i+1;
    }
    bf_link(app,"collie-desktop");bf_link(h_join(dest,"collie-web"),"collie-desktop");
    bf_link(h_join(bin,"collie"),app);bf_link(h_join(bin,"collie-web"),app);
    web_copy("web/collie-web.service",unit);
    h_print(1,"Installed Collie. Run systemctl --user daemon-reload and systemctl --user restart collie-web when idle.\n");
    return 0;
}
