// Shared by the native launchers and the Android packager.
fn collie_version(){return "0.0.2";}
// Development APKs used code 1. Android compares the code during upgrades.
fn collie_android_version_code(){return 3;}
fn collie_show_version(){
    h_print(1,"Collie ");h_print(1,collie_version());h_print(1,"\n");return 0;
}
