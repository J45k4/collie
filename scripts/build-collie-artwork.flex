// Offline packaging of the small shared drawable set. Re-run after replacing
// the two ImageGen originals. Keep large textures out of repeated chat rows.
import "../flexscript/scripts/lib/build.flex";
import "../desktop/icons.flex";

fn ca_write(c,image,name,width){
    h_assert(image,image_error(c));
    let out=image_resize(c,image,width,image_height(image)*width/image_width(image));
    image_free(image);h_assert(out,image_error(c));
    let png=image_encode_png(c,out);image_free(out);h_assert(png,image_error(c));
    let path=h_cat3("android/res/drawable-nodpi/collie_",name,".png");
    h_save_bytes(path,image_blob_data(png),image_blob_size(png),420);
    image_blob_free(png);return 0;
}
fn ca_pack(c,file,name,width){
    let bytes=h_read(h_join("docs/layout-concepts",file));
    return ca_write(c,image_decode(c,bytes,h_file_size),name,width);
}
fn ca_box(p,x,y,w,h,r,color){
    ci_line(p,x+r,y,x+w-r,y,color);ci_arc(p,x+w-r,y+r,r,1,color);
    ci_line(p,x+w,y+r,x+w,y+h-r,color);ci_arc(p,x+w-r,y+h-r,r,2,color);
    ci_line(p,x+w-r,y+h,x+r,y+h,color);ci_arc(p,x+r,y+h-r,r,3,color);
    ci_line(p,x,y+h-r,x,y+r,color);ci_arc(p,x+r,y+r,r,4,color);return 0;
}
fn main(argc,argv){
    h_environment(argc,argv);let c=image_context();h_assert(c,"Image library unavailable");
    ca_pack(c,"chat-avatar.png","face",128);
    ca_pack(c,"miniapps-lake.png","lake",1080);
    let muted=0xffbcb5a6;let white=0xffedf2ed;let green=0xffaee3c5;
    let p=image_create(c,384,384,1);
    let i=0;while i<4{ca_box(p,25+(i%2)*110,25+(i/2)*110,79,79,15,white);i=i+1;}
    ca_write(c,p,"apps",72);
    p=image_create(c,384,384,1);
    ci_line(p,210,50,210,140,muted);ci_arc(p,180,140,30,2,muted);ci_line(p,180,170,82,170,muted);
    ci_line(p,82,170,30,210,muted);ci_line(p,30,210,30,50,muted);ci_arc(p,60,50,30,4,muted);
    ci_line(p,60,20,180,20,muted);ci_arc(p,180,50,30,1,muted);ca_write(c,p,"thread",72);
    p=image_create(c,384,384,1);
    ca_box(p,83,83,132,132,23,muted);ci_line(p,157,48,157,50,muted);ci_arc(p,134,48,23,1,muted);
    ci_line(p,134,25,48,25,muted);ci_arc(p,48,48,23,4,muted);ci_line(p,25,48,25,134,muted);
    ci_arc(p,48,134,23,3,muted);ci_line(p,48,157,50,157,muted);ca_write(c,p,"copy",72);
    p=image_create(c,384,384,1);ca_box(p,87,18,66,125,33,white);
    ci_line(p,54,102,54,113,white);ci_arc(p,120,113,66,3,white);
    ci_line(p,186,102,186,113,white);ci_arc(p,120,113,66,2,white);
    ci_line(p,120,180,120,219,white);ci_line(p,84,219,156,219,white);
    ca_write(c,p,"mic",72);
    p=image_create(c,384,384,1);ci_arc(p,120,136,82,0,green);
    ci_line(p,95,20,145,20,green);ci_line(p,120,21,120,53,green);ci_line(p,179,76,197,58,green);
    ci_line(p,120,136,120,82,green);ca_write(c,p,"timer",72);
    p=image_create(c,384,384,1);ci_arc(p,120,130,80,0,green);
    ci_line(p,120,82,120,130,green);ci_line(p,120,130,154,149,green);
    ci_line(p,20,56,60,23,green);ci_line(p,180,23,220,56,green);
    ci_line(p,61,189,42,213,green);ci_line(p,179,189,198,213,green);
    ca_write(c,p,"alarm",72);
    p=image_create(c,384,384,1);let yellow=0xff87d2ff;
    ci_arc(p,60,58,25,4,yellow);ci_line(p,60,33,125,33,yellow);ci_line(p,35,58,35,180,yellow);
    ci_arc(p,60,180,25,3,yellow);ci_line(p,60,205,182,205,yellow);ci_arc(p,182,180,25,2,yellow);ci_line(p,207,180,207,120,yellow);
    ci_line(p,89,150,99,111,yellow);ci_line(p,99,111,191,19,yellow);ci_line(p,191,19,220,48,yellow);
    ci_line(p,220,48,128,140,yellow);ci_line(p,128,140,89,150,yellow);ci_line(p,169,41,198,70,yellow);
    ca_write(c,p,"notes",72);
    p=image_create(c,384,384,1);let blue=0xffe8d49f;
    ci_line(p,97,30,62,210,blue);ci_line(p,178,30,143,210,blue);
    ci_line(p,42,85,214,85,blue);ci_line(p,26,155,198,155,blue);
    ca_write(c,p,"tally",72);
    image_context_free(c);return 0;
}
