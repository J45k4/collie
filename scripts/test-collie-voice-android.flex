// An isolated instrumentation APK intercepts external recognition and Clock
// intents. Only an explicit disposable emulator may run the interactive test.
import "lib/qa.flex";
import "../android/build.flex";
global voice_tools=0;
global voice_adb=0;
fn voice_build(){
    let key=qa_bin("development.keystore");h_assert(h_exists(key),"Build Collie with the development signer first");
    let jar=h_join(ab_sdk,"platforms/android-36/android.jar");let manifest=qa_path("AndroidManifest.xml");
    h_save(manifest,"<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"org.flexscript.collie.test\">\n<uses-sdk android:minSdkVersion=\"26\" android:targetSdkVersion=\"36\"/>\n<instrumentation android:name=\"org.flexscript.collie.ClockVoiceTest\" android:targetPackage=\"org.flexscript.collie\"/>\n<application android:hasCode=\"true\"/>\n</manifest>\n");
    let classes=qa_dir("classes");let dex=qa_dir("dex");
    let dependencies=ab_join(ab_files(qa_bin("dependencies"),".jar",1),":");
    let path=h_cat3(h_cat3(jar,":",qa_bin("classes")),":",dependencies);
    let args=h_args("javac","-classpath",path,"--release","11","-d");
    h_add(args,classes);h_add(args,"tests/collie/ClockVoiceTest.java");h_add(args,"tests/collie/VoiceCallChecks.java");
    h_add(args,"tests/collie/LiveVoiceChecks.java");h_ok(args);
    args=h_args(h_join(voice_tools,"d8"),"--lib",jar,"--min-api","26","--output");h_add(args,dex);
    qa_append(args,ab_files(classes,".class",1));h_ok(args);
    let apk=qa_path("voice.apk");let signer=h_join(voice_tools,"apksigner");
    args=h_args(h_join(voice_tools,"aapt2"),"link","-I",jar,"--manifest",manifest);qa_pair(args,"-o",apk);h_ok(args);
    let entries=load64(az_open(apk)+16);let packed=qa_append(h_vec(),entries);
    h_add(packed,az_file("classes.dex",h_join(dex,"classes.dex"),0));az_write(apk,packed);
    args=h_args(signer,"sign","--ks",key,"--ks-pass","pass:android");h_add(args,apk);h_ok(args);
    h_ok(h_args(signer,"verify",apk,0,0,0));qa_pass("Built and verified the signed Clock and voice instrumentation");return apk;
}
fn voice_cmd(parts){return qa_append(qa_append(h_vec(),voice_adb),qa_words(parts));}
fn voice_capture(dir,name){
    let cmd=voice_cmd("exec-out run-as org.flexscript.collie cat");h_add(cmd,h_join("files",name));let p=h_ok(cmd);
    let bytes=h_size(load64(p+16));h_assert(bytes>8 && h_bytes(h_out(p),h_unhex("89504e470d0a1a0a"),8),"Invalid phone capture");
    h_save_bytes(h_join(dir,name),h_out(p),bytes,384);
}
fn main(argc,argv){
    qa_begin(argc,argv);h_timeout=90000;h_assert(qa_arg("--out"),"Provide the Collie development build directory with --out");
    let sdk=h_getenv("ANDROID_HOME");if !h_len(sdk){sdk=h_join(h_getenv("HOME"),"Android/Sdk");}
    ab_sdk=h_absolute(qa_opt("--sdk",sdk));voice_tools=h_join(h_join(ab_sdk,"build-tools"),qa_opt("--build-tools","36.1.0"));
    let java=qa_opt("--java-home",0);if java{h_setenv("JAVA_HOME",java);h_setenv("PATH",h_cat3(h_join(java,"bin"),":",h_getenv("PATH")));}
    let only=qa_arg("--build-only");
    if !only{
        let serial=qa_opt("--serial","");h_assert(h_starts(serial,"emulator-"),"Select a disposable Android emulator with --serial");
        voice_adb=h_args(h_join(ab_sdk,"platform-tools/adb"),"-s",serial,0,0,0);
        h_assert(h_equal(h_trim(h_out(h_ok(voice_cmd("shell getprop ro.kernel.qemu")))),"1"),"A test emulator is required");
    }
    let apk=voice_build();if only{return 0;}
    let captures=qa_opt("--captures",0);
    if captures{
        let check=h_wait(h_spawn(voice_cmd("shell run-as org.flexscript.collie id"),"",0));
        h_assert(!h_status(check) && h_has(h_out(check),"uid="),"Install the matching debug build of Collie for --captures");
    }
    let cmd=voice_cmd("install --no-incremental -r");h_add(cmd,apk);h_ok(cmd);
    let calls=qa_arg("--calls");let rtc=qa_arg("--webrtc");
    h_assert(!calls || !rtc,"Run --webrtc and --calls separately");
    cmd=voice_cmd("shell am instrument -w");
    if rtc{h_timeout=150000;qa_append(cmd,qa_words("-e webrtc yes"));}
    if calls{qa_append(cmd,qa_words("-e calls yes"));}
    if captures{qa_append(cmd,qa_words("-e capture yes"));}
    h_add(cmd,"org.flexscript.collie.test/org.flexscript.collie.ClockVoiceTest");
    let result=h_out(h_ok(cmd));qa_line(result);
    if rtc{
        h_assert(h_has(result,"PASS live WebRTC"),"Live voice instrumentation failed");
        if captures{
            h_mkdir(captures);voice_capture(captures,"live-call.png");voice_capture(captures,"live-approval.png");
            voice_capture(captures,"live-fallback.png");voice_capture(captures,"live-tasks.png");voice_capture(captures,"live-results.png");
            voice_capture(captures,"live-browsers.png");voice_capture(captures,"live-typing.png");voice_capture(captures,"live-typing-muted.png");
            voice_capture(captures,"live-typing-listening.png");
        }
        return 0;
    }
    if calls{
        h_assert(h_has(result,"PASS hands-free calls"),"Voice call instrumentation failed");
        if captures{
            h_mkdir(captures);voice_capture(captures,"call-header.png");voice_capture(captures,"call-listening.png");
            voice_capture(captures,"call-speaking.png");voice_capture(captures,"call-typing-muted.png");
            voice_capture(captures,"call-typing-listening.png");
        }
        return 0;
    }
    h_assert(h_has(result,"PASS voice alarm"),"Voice instrumentation failed");
    if captures{h_mkdir(captures);voice_capture(captures,"phone-control.png");voice_capture(captures,"phone-manual.png");}
    return 0;
}
