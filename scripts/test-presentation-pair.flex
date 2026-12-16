// Short correctness runs. Do not treat these as performance evidence.
import "lib/qa-benchmark.flex";

fn main(argc,argv){
    wl_start(argc,argv,0,1);qb_options("scroll selection stream navigation");
    let bench=h_real(wl_required("--benchmark"));h_setenv("SDL_VIDEODRIVER","wayland");h_setenv("SDL_VIDEO_WAYLAND_SCALE_TO_DISPLAY","0");
    let rows=j_array();let i=0;
    while i<h_count(qb_scenes){
        let scene=h_at(qb_scenes,i);let first=0;let index=0;
        while index<2{
            let backend="sdl2";if index{backend="wayland";}
            let name=h_cat3(scene,"-",backend);h_setenv("FLEX_GUI_BACKEND",backend);
            let row=wl_scene(bench,name,qb_request(scene));qb_verify(row,scene,backend);
            if first{qb_pair(first,row);}else{first=row;}
            wl_capture(qa_bin(name),j_n(row,"pixel_width"),j_n(row,"pixel_height"));j_push(rows,row);index=index+1;
        }
        qa_pass(h_cat("Matched SDL and native presentation, 24 frames each for ",scene));i=i+1;
    }
    let report=qa_flag(qa_flag(j_object(),"correctness_only",1),"performance_acceptance",0);
    j_save(qa_bin("report.json"),j_set(report,"rows",rows));return 0;
}
