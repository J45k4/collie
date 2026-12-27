// An alternate container-start for this example. The regular Collie host,
// visual worker, display device, screenshot checks and cancellation are unchanged.
import "../../flexscript/scripts/lib/host.flex";

fn main(argc,argv){
    h_environment(argc,argv);
    let fd=h_getenv("COLLIE_FRAME_FD");
    h_assert(fd && h_number(fd)>2 && h_exists("/run/.containerenv") && h_equal(h_getenv("HOME"),"/home/demo"),"Requires Collie's private container");
    if argc==1{
        let xvfb=h_args("/usr/bin/xvfb-run","--server-num=77","--server-args=-screen 0 960x540x24 -nolisten tcp -noreset","/demo/start","--display",0);
        syscall(59,h_at(xvfb,0),xvfb+8,h_env,0,0,0);
        h_die("Cannot launch the private X server");
    }
    h_assert(h_equal(h_getenv("DISPLAY"),":77") && h_exists("/opt/blender/blender") && h_exists("/output/Model.blend"),"Demo mounts unavailable");
    h_mkdir("/home/demo/runtime");h_setenv("XDG_RUNTIME_DIR","/home/demo/runtime");
    h_setenv("LIBGL_ALWAYS_SOFTWARE","1");h_setenv("LP_NUM_THREADS","4");h_setenv("OMP_NUM_THREADS","4");
    h_setenv("COLLIE_FRAME_FD",0);
    let config=h_buffer();
    h_text(config,"<JWM><Desktops width=\"1\" height=\"1\"><Background type=\"solid\">#1b3039</Background></Desktops>\n");
    h_text(config,"<Group><Class>Blender</Class><Class>blender</Class><Option>notitle</Option><Option>noborder</Option><Option>hmax</Option><Option>vmax</Option></Group>\n");
    h_text(config,"<TrayStyle><Font>DejaVu Sans-12</Font><Background>#0d191e</Background><Foreground>#f2f5ee</Foreground></TrayStyle>\n");
    h_text(config,"<Tray x=\"0\" y=\"-1\" height=\"38\"><TrayButton label=\"  Open Blender  \">exec:/opt/blender/blender --factory-startup --disable-autoexec --offline-mode -t 4 --gpu-backend opengl /output/Model.blend</TrayButton><TaskList/><Clock format=\"%H:%M\"/></Tray>\n</JWM>\n");
    h_save("/home/demo/.jwmrc",h_data(config));
    let wm=h_args("/usr/bin/jwm",0,0,0,0,0);
    let pid=syscall(57,0,0,0,0,0,0);h_assert(pid>=0,"Cannot start window manager");
    if !pid{
        // JWM and Blender must never inherit the control pipe or frame fd.
        h_close_inherited();h_close(0);syscall(2,"/dev/null",0,0,0,0,0);
        syscall(33,2,1,0,0,0,0);
        syscall(59,h_at(wm,0),wm+8,h_env,0,0,0);syscall(60,127,0,0,0,0,0);
    }
    h_sleep(350);
    let device=h_args("/demo/device",fd,0,0,0,0);
    syscall(59,"/demo/device",device+8,h_env,0,0,0);h_die("Cannot launch the display device");
}
