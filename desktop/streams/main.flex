import "publisher.flex";
import "player.flex";
fn main(argc,argv){
    h_environment(argc,argv);syscall(95,63,0,0,0,0,0);
    if argc>=3{
        let mode=load64(argv+8);let path=load64(argv+16);
        if h_equal(mode,"init") && argc==5{return ls_init(path,load64(argv+24),load64(argv+32));}
        if argc==5 && (h_equal(mode,"probe") || h_equal(mode,"view")){
            return ls_client(argv,path,load64(argv+24),load64(argv+32),h_equal(mode,"view"));
        }
        if argc==3{
            h_assert(ls_dir(path),"Use a private stream folder owned by you (mode 0700)");
            if h_equal(mode,"serve") || h_equal(mode,"rotate"){
                let lock=syscall(2,path,0xb0000,0,0,0,0);
                h_assert(lock>=0 && syscall(73,lock,6,0,0,0,0)==0,"Stop the active publisher first");
                if h_equal(mode,"rotate"){
                    ls_rotate(path);ls_private(h_join(path,"viewer.colliestream"),"");
                    h_print(1,"Playback credentials revoked. Start the publisher and pair again.\n");return 0;
                }
            }
            let raw=ls_read(h_join(path,"sources.json"),65536);
            let config=ls_config(raw);
            h_assert(config,"Invalid sources.json. Check the address, source IDs, device and media settings.");
            if h_equal(mode,"serve"){
                ls_runtime(argv,1);let result=ls_serve(path,config,raw);ls_finish();return result;
            }
            if h_equal(mode,"check"){
                h_print(1,h_cat3("Valid configuration · ",h_int(j_count(j_get(config,"sources")))," source(s)\n"));return 0;
            }
        }
    }
    h_print(2,"Usage: collie-stream init DIR IP PORT | check DIR | serve DIR | rotate DIR | probe PROFILE ID video|audio\n");
    return 2;
}
