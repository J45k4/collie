// Self-modifiable Flexscript UI API. Edits live in files/self/work/; stock Safe Boot UI stays immutable.
fn ui_self_status(){return db_rpc(db_request("self_ui_status"));}
fn ui_self_list(path){let r=db_request("self_ui_list");db_add(r,db_text(path));return db_rpc(r);}
fn ui_self_read(path,offset,limit){let r=db_request("self_ui_read");db_add(r,db_text(path));db_add(r,db_int(offset));db_add(r,db_int(limit));return db_rpc(r);}
fn ui_self_read_stock(path,offset,limit){let r=db_request("self_ui_read_stock");db_add(r,db_text(path));db_add(r,db_int(offset));db_add(r,db_int(limit));return db_rpc(r);}
fn ui_self_write(path,text){let r=db_request("self_ui_write");db_add(r,db_text(path));db_add(r,db_text(text));return db_word(db_rpc(r));}
fn ui_self_replace(path,target,replacement){let r=db_request("self_ui_replace");db_add(r,db_text(path));db_add(r,db_text(target));db_add(r,db_text(replacement));return db_word(db_rpc(r));}
fn ui_self_delete(path){let r=db_request("self_ui_delete");db_add(r,db_text(path));return db_word(db_rpc(r));}
fn ui_self_rollback(){return db_rpc(db_request("self_ui_rollback"));}
fn ui_self_reset_stock(){return db_rpc(db_request("self_ui_reset_stock"));}
fn ui_self_check(){let ticket=db_rpc(db_request("self_ui_check"));if !ticket{return 0;}let id=db_word(ticket);syscall(10001,-4,0,0,0,0,0);let r=db_request("agent_answer");db_add(r,db_int(id));return db_rpc(r);}
fn ui_self_apply(note){let r=db_request("self_ui_apply");db_add(r,db_text(note));let ticket=db_rpc(r);if !ticket{return 0;}let id=db_word(ticket);syscall(10001,-4,0,0,0,0,0);r=db_request("agent_answer");db_add(r,db_int(id));return db_rpc(r);}
