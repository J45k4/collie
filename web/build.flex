// Compatibility build target. Both packages have the same entry point.
import "../desktop/package.flex";
fn main(argc,argv){return bf_package(argc,argv,"build/collie-web",1);}
