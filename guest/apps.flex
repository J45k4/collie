// Collie Mini-OS App Gallery API. Build, edit, compile and launch isolated Flexscript mini-apps.
fn app_list(){return db_rpc(db_request("self_app_list"));}
fn app_read(id){let r=db_request("self_app_read");db_add(r,db_text(id));return db_rpc(r);}
fn app_read_sdk(){return db_rpc(db_request("self_app_read_sdk"));}
fn app_save(id,title,subtitle,icon,color,source){let r=db_request("self_app_save");db_add(r,db_text(id));db_add(r,db_text(title));db_add(r,db_text(subtitle));db_add(r,db_text(icon));db_add(r,db_text(color));db_add(r,db_text(source));return db_word(db_rpc(r));}
fn app_replace(id,target,replacement){let r=db_request("self_app_replace");db_add(r,db_text(id));db_add(r,db_text(target));db_add(r,db_text(replacement));return db_word(db_rpc(r));}
fn app_delete(id){let r=db_request("self_app_delete");db_add(r,db_text(id));return db_word(db_rpc(r));}
fn app_build(id){let r=db_request("self_app_build");db_add(r,db_text(id));let ticket=db_rpc(r);if !ticket{return 0;}let tid=db_word(ticket);syscall(10001,-4,0,0,0,0,0);r=db_request("agent_answer");db_add(r,db_int(tid));return db_rpc(r);}
fn app_launch(id){let r=db_request("self_app_launch");db_add(r,db_text(id));let ticket=db_rpc(r);if !ticket{return 0;}let tid=db_word(ticket);syscall(10001,-4,0,0,0,0,0);r=db_request("agent_answer");db_add(r,db_int(tid));return db_rpc(r);}
