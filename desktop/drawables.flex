// Android resolves these by resource name. Package the same small bitmaps for Linux.
fn collie_drawables(){return j_parse("[\"face\",\"lake\",\"apps\",\"copy\",\"thread\",\"timer\",\"alarm\",\"notes\",\"tally\"]");}
fn collie_drawable_path(name){return h_cat3("android/res/drawable-nodpi/collie_",name,".png");}
// Order matches the desktop icon rasterizer. The same list drives both
// packaging and the service's resource bindings.
fn collie_icons(){return j_parse("[\"new-chat\",\"new-project\",\"settings\",\"menu\",\"collapse\",\"reply\",\"turn\",\"folder\",\"workers\",\"terminal\",\"search\",\"threads\",\"close\",\"plus\",\"arrow\",\"pin\",\"chevron\",\"expand\",\"restart\",\"pause\",\"play\",\"pointer\",\"resize\"]");}
