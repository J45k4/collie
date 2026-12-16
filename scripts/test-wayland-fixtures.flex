// Run the SDK's compiled rendering fixtures directly. Independent C probes
// use the public graphics APIs to verify the driver's observations.
import "lib/qa-benchmark.flex";
import "lib/qa-window.flex";

global wf_kind=0;
global wf_oracle=0;
global wf_fonts=0;
global wf_captures=0;
global wf_rows=0;
global wf_sources=0;
global wf_binaries=0;
fn wf_is(kind){return h_equal(wf_kind,kind);}
fn wf_source(names){
    let paths=qa_words(names);let i=0;
    while i<h_count(paths){
        let key=h_join("flexscript",h_at(paths,i));qa_str(wf_sources,key,h_sha(key));i=i+1;
    }
}
fn wf_flags(args,options){
    let p=h_run(qa_append(h_args("pkg-config",0,0,0,0,0),qa_words(options)));
    qa_append(args,qa_words(h_out(h_check(p,0,0))));
}
fn wf_cc(source,library){
    wf_oracle=qa_bin("oracle.so");let args=qa_words("cc -shared -fPIC -O2 -Wall -Wextra -Werror");
    let file=h_cat3("tests/tooling/",source,".c");wf_source(file);h_add(args,h_join("flexscript",file));qa_pair(args,"-o",wf_oracle);
    if wf_is("font-sizing"){wf_flags(args,"--cflags SDL2_ttf freetype2 harfbuzz");wf_flags(args,"--libs freetype2 harfbuzz");}
    if wf_is("sdl-presentation"){wf_flags(args,"--cflags --libs sdl2 wayland-client");}
    if library{h_add(args,library);}h_ok(args);
}
fn wf_font(pattern){
    let p=h_run(h_args("fc-match","-f","%{file}",pattern,0,0));let font=h_trim(h_out(h_check(p,0,0)));
    h_assert(h_exists(font),"Cannot resolve test font");return j_string(font);
}
fn wf_init(){
    // The SDK fixtures expect the original asset layout and a writable build
    // folder. Keep both in the disposable profile with the current app icon.
    if wf_is("model-copy") || wf_is("measure-reuse"){
        let icon="android/res/drawable-nodpi/collie_border_collie.png";let target=qa_path(h_cat("apps/collie/",icon));
        h_mkdir(h_dir(target));qa_copy(icon,target);qa_dir("build");
    }
    wf_rows=j_array();wf_captures=j_object();wf_sources=j_object();wf_binaries=j_object();
    qa_str(wf_sources,"scripts/test-wayland-fixtures.flex",h_sha("scripts/test-wayland-fixtures.flex"));
    if wf_is("egl-config"){wf_cc("egl-config","-lEGL");wf_source("tests/ui/egl-config.flex tests/ui/egl-config-driver.flex");}
    else if wf_is("gpu-timing"){wf_cc("gpu-timing","-lGL");wf_source("tests/ui/gpu-timing.flex tests/ui/gpu-timing-driver.flex tests/ui/gpu-present-driver.flex");}
    else if wf_is("renderer-state"){wf_cc("renderer-state","-lGL");wf_source("tests/ui/renderer-state.flex");}
    else if wf_is("font-sizing"){
        wf_cc("bitmap-font","-ldl");wf_source("tests/ui/font-sizing.flex libs/gui/draw.flex libs/gui/text/bitmap-size.flex");
        wf_fonts=qa_one(wf_font("sans-serif"));j_push(wf_fonts,wf_font("sans-serif:charset=1f44b"));
    }
    else if wf_is("canvas-clear"){wf_source("libs/gui/renderer/gl.flex libs/gui/canvas.flex libs/gui/draw.flex tests/ui/canvas-clear.flex");}
    else if wf_is("measure-reuse"){wf_source("libs/ui/desktop.flex libs/ui/desktop/model.flex libs/ui/desktop/layout.flex libs/gui/metrics.flex tests/ui/measure-reuse.flex");}
    else if wf_is("model-copy"){wf_source("scripts/lib/json.flex libs/ui/desktop/model.flex libs/ui/desktop/events.flex tests/ui/model-copy.flex");}
    else if wf_is("sdl-presentation"){wf_cc("sdl-wayland",0);}
    else{h_assert(wf_is("window") || wf_is("presentation"),"Unknown Wayland fixture");}
}
fn wf_capture(dir,row){
    let files=h_entries(dir);let count=0;let i=0;
    while i<h_count(files){
        let name=h_at(files,i);
        if qa_suffix(name,".rgba"){
            let path=h_join(dir,name);count=count+1;
            if wf_is("font-sizing"){wl_capture(h_slice(path,h_len(path)-5),j_n(row,"pixel_width"),j_n(row,"pixel_height"));}
            else{
                let w=j_n(row,"width");let h=j_n(row,"height");if h_starts(name,"layer-"){w=32;h=24;}
                h_assert(qa_size(path)==w*h*4,"Wrong canvas capture dimensions");
                let info=qa_str(qa_num(j_object(),"bytes",qa_size(path)),"sha256",h_sha(path));
                if j_get(wf_captures,name){h_assert(qa_same(info,j_need(wf_captures,name)),h_cat("Different canvas bytes in ",name));}
                else{j_set(wf_captures,name,info);}
            }
        }i=i+1;
    }
    if wf_is("canvas-clear"){h_assert(count==6 && j_count(wf_captures)==6,"Missing canvas clear scenes");}
    else{h_assert(count>=5,"Missing bitmap font captures");}
}
fn wf_egl(row){
    h_assert(j_n(row,"independent_oracle") && j_n(row,"identical_pixels") && j_n(row,"egl_error_after")==0x3000,"EGL oracle mismatch");
    h_assert(j_n(row,"config_id")==j_n(row,"surface_config_id") && j_n(row,"surface_width")==j_n(row,"gui_pixel_width") && j_n(row,"surface_height")==j_n(row,"gui_pixel_height"),"Surface configuration differs");
    let name=qb_lower(j_s(row,"gl_renderer"));h_assert(h_len(name) && !h_has(name,"llvmpipe") && !h_has(name,"softpipe") && !h_has(name,"software"),"Hardware GPU required");
    let first=qa_find(wf_rows,"backend",j_s(row,"backend"));
    if first{
        let keys=qa_words("red_bits green_bits blue_bits alpha_bits depth_bits stencil_bits buffer_bits sample_buffers samples surface_type renderable_type minimum_swap_interval maximum_swap_interval swap_behavior render_buffer client_api gl_renderer gl_version");
        let i=0;while i<h_count(keys){let key=h_at(keys,i);h_assert(qa_same(j_need(row,key),j_need(first,key)),h_cat("Inconsistent EGL ",key));i=i+1;}
    }
}
fn wf_gpu(row){
    h_assert(j_n(row,"timer_bits")==64 && j_n(row,"independent_oracle") && j_n(row,"identical_pixels") && j_n(row,"owned_cleanup"),"Timer ABI, ownership or pixel mismatch");
    let rows=j_need(row,"rows");h_assert(j_count(rows)==3,"Missing GPU samples");let i=0;
    while i<3{
        let q=j_at(rows,i);let start=j_n(q,"start_ns");let end=j_n(q,"end_ns");
        h_assert(start>4294967296 && end>=start && j_n(q,"elapsed_ns")==end-start,"Invalid 64-bit timer result");
        if cj_int(row,"includes_present_call"){
            let draw=j_n(q,"draw_end_ns");let present=j_n(q,"present_start_ns");
            h_assert(j_n(row,"explicit_final_flush") && start<=draw && draw<=present && present<=end,"Invalid GPU presentation order");
            h_assert(j_n(q,"draw_elapsed_ns")==draw-start && j_n(q,"present_elapsed_ns")==end-present,"Inconsistent GPU timing intervals");
        }
        i=i+1;
    }
}
fn wf_check(row,dir){
    if wf_is("gpu-timing"){wf_gpu(row);}
    if wf_is("egl-config"){wf_egl(row);}
    if wf_is("renderer-state"){
        h_assert(j_n(row,"byte_identical") && j_n(row,"independent_driver_state") && j_n(row,"cached_draws")<j_n(row,"reference_draws") && !j_n(row,"gl_error"),"Cached state differs from driver oracle");
    }
    if wf_is("measure-reuse"){
        h_assert(j_n(row,"checks")==20 && j_n(row,"reused_draws")==20 && j_n(row,"ancestor_reflow") && j_n(row,"byte_identical") && j_n(row,"geometry_identical") && !j_n(row,"gl_error") && j_n(row,"cache_bytes")==32768,"Layout reuse changed the render or cache");
    }
    if wf_is("model-copy"){
        h_assert(j_n(row,"checks")==15 && j_n(row,"byte_identical") && j_n(row,"state_identical") && j_n(row,"source_arena_released") && j_n(row,"compaction_updates")==400 && j_n(row,"candidate_peak_arena_bytes")<=j_n(row,"reference_peak_arena_bytes"),"Model ownership or compaction failed");
    }
    if wf_is("canvas-clear"){h_assert(j_n(row,"checks")==6 && !j_n(row,"gl_error"),"Canvas clear failed");wf_capture(dir,row);}
    if wf_is("font-sizing"){h_assert(j_count(j_need(row,"cases"))==10,"Font metrics cases missing");wf_capture(dir,row);}
}
fn wf_run(binary,index,backend){
    let env=h_env;h_setenv("FLEX_GUI_BACKEND",backend);h_setenv("SDL_VIDEODRIVER","wayland");
    if !wf_is("gpu-timing") && !wf_is("renderer-state"){
        h_setenv("SDL_VIDEO_WAYLAND_SCALE_TO_DISPLAY","0");h_setenv("SDL_RENDER_DRIVER","opengl");
    }
    let label=h_cat3(h_int(index),"-",backend);let dir=qa_bin(label);h_mkdir(dir);
    let path=h_join(dir,"report.json");let args=h_args(binary,wf_oracle,0,0,0,0);
    if wf_is("canvas-clear"){h_add(args,h_cat(dir,"/"));}
    if wf_is("model-copy"){h_add(args,h_join(dir,"capture-"));}
    if wf_is("font-sizing"){
        h_add(args,j_value(j_at(wf_fonts,0)));h_add(args,j_value(j_at(wf_fonts,1)));
        h_add(args,h_join(dir,"size-"));path=h_join(dir,"size-report.json");
    }else{h_add(args,path);}
    wl_finish(h_join(label,"client"),h_spawn(args,"",qa_work),60000,0);h_env=env;
    let row=qa_load(path);if !wf_is("renderer-state"){h_assert(qa_is(row,"backend",backend),"Wrong rendering backend");}
    wf_check(row,dir);j_push(wf_rows,row);qa_pass(h_cat3(wf_kind," ",label));
}
fn main(argc,argv){
    wl_start(argc,argv,0,1);wf_kind=wl_required("--kind");h_timeout=80000;wf_init();
    if wf_is("window"){return qz_test(h_real(wl_required("--binary")));}
    if wf_is("sdl-presentation"){
        let args=qa_words("cc -DSDL_OBSERVER_MAIN -O2 -Wall -Wextra -Werror flexscript/tests/tooling/sdl-wayland.c");
        qa_pair(args,"-o",qa_bin("abi"));wf_flags(args,"--cflags --libs sdl2 wayland-client");h_ok(args);
        let abi=h_run(h_args(qa_bin("abi"),0,0,0,0,0));
        h_assert(h_equal(h_trim(h_out(h_check(abi,0,0))),"72 4 8 16 6"),"Public SDL SysWMinfo ABI differs");
    }
    if wf_is("sdl-presentation") || wf_is("presentation"){return wp_test(h_real(wl_required("--binary")),wf_is("sdl-presentation"),wf_oracle);}
    let i=1;let index=0;
    while i<argc{
        if h_equal(load64(argv+i*8),"--binary"){
            i=i+1;h_assert(i<argc,"Missing fixture");let binary=h_real(load64(argv+i*8));qa_str(wf_binaries,binary,h_sha(binary));
            if !wf_is("renderer-state"){wf_run(binary,index,"sdl2");}wf_run(binary,index,"wayland");index=index+1;
        }i=i+1;
    }
    h_assert(index>0,"Expected --binary");let report=qa_flag(j_object(),"correctness_only",1);j_set(report,"rows",wf_rows);
    j_set(report,"source_sha256",wf_sources);j_set(report,"binary_sha256",wf_binaries);
    if wf_is("canvas-clear"){j_set(report,"captures",wf_captures);qa_flag(report,"byte_identical",1);}
    if wf_oracle{qa_str(report,"oracle_sha256",h_sha(wf_oracle));}
    if wf_fonts{j_set(report,"fonts",wf_fonts);qa_flag(report,"software_correctness_only",0);j_set(report,"binaries",wf_binaries);}
    j_save(qa_bin("report.json"),report);return 0;
}
