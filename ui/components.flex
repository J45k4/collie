import "markdown.flex";
fn cu_login_label(){
    if !cu_desktop(){return "Choose login file…";}
    if cu_account_login_running(){return "Continue sign-in";}
    return "Sign in again";
}
fn cu_login_detail(){
    if !cu_desktop(){return "Choose an updated Codex auth.json file to reconnect.";}
    return "Sign in to ChatGPT to continue. Your conversation is saved.";
}
view cu_login_recovery(key){
    column(key,gap:10){
        text(cu_key(key,"-title"),text:"Sign-in required",size:16,font:"medium",color:"#edf2ed");
        text(cu_key(key,"-detail"),text:cu_login_detail(),size:14,color:"#c4cecf");
        button(cu_key(key,"-signin"),text:cu_login_label(),action:"relogin",enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:44,padding_x:16,size:15,color:"#10151a",background:"#c5e3ae",radius:10,align:"center");
    }
}
view cu_header(key,title,back){
    row(cu_key(key,"-header"),padding_x:16,padding_y:12,gap:12){
        button(cu_key(key,"-back"),text:"‹",description:back,action:"back",size:28,align:"center",width:46,height:46,color:"#c5e3ae");
        text(cu_key(key,"-title"),text:title,size:23,font:"medium",color:"#edf2ed",weight:1);
    }
}
view cu_action(key,title,action,id){
    button(key,text:title,description:title,action:action,action_id:id,padding:14,min_height:48,size:15,color:"#edf2ed",background:"#232c33",radius:12);
}
view cu_fold(key,title,body,code){
    column(cu_key(key,"-fold"),background:"#191f25",radius:16,border_width:1,border_color:"#2c353b",padding:12,gap:8){
        button(cu_key(key,"-toggle"),text:cu_fold_label(title,cu_expanded(cu_key(key,"-toggle"))),description:cu_fold_label(title,cu_expanded(cu_key(key,"-toggle"))),action:"fold",size:14,color:"#c5e3ae",min_height:44);
        if cu_expanded(cu_key(key,"-toggle")){
            row(cu_key(key,"-tools")){
                text(cu_key(key,"-lines"),text:cu_line_label(body),size:11,color:"#8e9d9f",weight:1);
                button(cu_key(key,"-copy"),text:"Copy",description:cu_copy_label(code),action:"copy",action_id:cu_copy_text(body),color:"#c5e3ae",min_height:40);
            }
            if code{
                hscroll(cu_key(key,"-scroll")){
                    row(cu_key(key,"-code-row"),padding:10,gap:12,background:"#0d1217"){
                        text(cu_key(key,"-numbers"),text:cu_line_numbers(body),font:"monospace",size:12,color:"#8e9d9f",align:"end",line_height:4);
                        text(cu_key(key,"-body"),text:body,runs:cu_code_runs(body),font:"monospace",selectable:1,size:12,color:"#d8e2e7",line_height:4);
                    }
                }
            }else{
                text(cu_key(key,"-body"),text:body,font:"monospace",selectable:1,size:13,color:"#dce9d7",line_height:4);
            }
        }
    }
}
view cu_file_tile(key,file,remove,index){
    let path=cu_file_title(file);
    row(key,padding:10,gap:8,radius:12,background:"#232c33",action:"preview",action_id:cu_preview(file),description:cu_key("Attachment · ",path),width:240,min_height:72){
        if h_len(cj_text(file,"image_id")){
            image(cu_key(key,"-thumb"),source:cu_key("preview:",cj_text(file,"image_id")),description:cu_key("Image preview: ",path),width:48,height:48);
        }
        column(cu_key(key,"-labels"),weight:1,gap:5){
            text(cu_key(key,"-name"),text:path,max_lines:1,size:13,color:"#edf2ed");
            text(cu_key(key,"-bytes"),text:cu_file_caption(file),size:11,color:"#8e9d9f");
        }
        if remove{
            button(cu_key(key,"-remove"),text:"×",description:cu_key("Remove attachment: ",path),action:"remove_attachment",action_id:index+1,align:"center",width:44,height:48,color:"#8e9d9f",size:24);
        }
    }
}
view cu_media_sample(key,file){
    let stamp=cu_media_time(cj_int(file,"at_ms"));
    column(key,gap:4,weight:1,action:"preview",action_id:cu_preview(file),description:cu_key("Open video frame at ",stamp)){
        image(cu_key(key,"-image"),source:cu_key("preview:",cj_text(file,"image_id")),description:cu_key("Frame at ",stamp),height:cu_sample_height(),width:-1,background:"#0e1519");
        text(cu_key(key,"-time"),text:stamp,size:12,color:"#cad6d8",align:"center");
    }
}
view cu_media_samples(key,file,start){
    row(key,gap:6){
        each i in cu_indices(cu_array(file,"frames"),start,3){
            use cu_media_sample(cu_k(cu_key(key,"-sample-"),i),cu_media_frame_file(file,i));
        }
    }
}
view cu_view_tile(key,file){
    let kind=cj_text(file,"type");
    column(cu_key(key,"-container")){
        if h_equal(kind,"video") || h_equal(kind,"audio"){
            column(key,padding:12,gap:8,background:"#232c33",radius:10){
                text(cu_key(key,"-title"),text:cj_text(file,"path"),max_lines:2,size:14,color:"#edf2ed",font:"medium");
                text(cu_key(key,"-summary"),text:cu_media_summary(file),size:13,color:"#c5e3ae");
                if h_equal(kind,"video"){
                    use cu_media_samples(cu_key(key,"-first"),file,0);
                    if j_count(cu_array(file,"frames"))>3{use cu_media_samples(cu_key(key,"-second"),file,3);}
                }
            }
        }else{
            use cu_document_view(key,file);
        }
    }
}
view cu_document_view(key,file){
    let path=cj_text(file,"path");let type=cj_text(file,"type");let image=h_equal(type,"image");let prefix=cu_view_label(file,0);let title=cu_view_label(file,1);let button=cu_view_label(file,2);
    column(key,padding:12,gap:10,background:"#232c33",radius:10,action:"preview",action_id:cu_preview(file),description:cu_key(prefix,path)){
        text(cu_key(key,"-title"),text:cu_key(title,path),size:14,color:"#c5e3ae",font:"medium");
        if image{
            image(cu_key(key,"-image"),source:cu_key("preview:",cj_text(file,"image_id")),description:cu_key("Image preview: ",path),height:180);
        }else{
            text(cu_key(key,"-excerpt"),text:cj_text(file,"text"),font:"monospace",max_lines:3,size:12,color:"#edf2ed");
        }
        text(cu_key(key,"-open"),text:button,size:12,color:"#c5e3ae");
    }
}
view cu_result(key,card){
    let o=cu_observation(card);let title=cu_result_state(o);let output=cj_text(o,"stdout");let error=cj_text(o,"stderr");
    column(key,padding:12,gap:8,background:"#191f25",radius:16,border_width:1,border_color:"#2c353b"){
        row(cu_key(key,"-header")){
            text(cu_key(key,"-name"),text:"VM result",weight:1,size:14,color:"#edf2ed");
            text(cu_key(key,"-state"),text:title,size:12,color:"#c5e3ae");
        }
        if cu_expanded(cu_key(key,"-toggle")){
            button(cu_key(key,"-toggle"),text:"Hide result",description:"Hide VM result",action:"fold",size:12,color:"#c5e3ae",min_height:44);
            if h_len(output){text(cu_key(key,"-stdout"),text:output,font:"monospace",selectable:1,size:13,color:"#dce9d7",line_height:4);}
            if h_len(error){text(cu_key(key,"-stderr"),text:error,font:"monospace",selectable:1,size:13,color:"#f1aaa6",line_height:4);}
            if !h_len(output) && !h_len(error){text(cu_key(key,"-empty"),text:"Finished without output",size:12,color:"#8e9d9f");}
            if cj_int(o,"output_truncated"){text(cu_key(key,"-truncated"),text:"Output truncated",size:12,color:"#f1aaa6");}
            each index in cu_indices(cu_array(o,"views"),0,4){use cu_view_tile(cu_key(key,cu_k("-view-",index)),j_at(cu_array(o,"views"),index));}
        }else{
            button(cu_key(key,"-toggle"),text:"Show result",description:"Show VM result",action:"fold",size:12,color:"#c5e3ae",min_height:44);
        }
    }
}
view cu_assistant_at(key,stamp){
    row(cu_key(key,"-assistant-header"),gap:12){
        image(cu_key(key,"-avatar"),source:"resource:drawable/collie_face",width:cu_picture_size(),height:cu_picture_size());
        text(cu_key(key,"-author"),text:"Collie",size:cu_body_size(),color:"#f8faf8",font:"medium");
        if h_len(stamp)==16{
            text(cu_key(key,"-time"),text:stamp+11,size:15,color:"#a8b7bf");
        }
    }
}
view cu_assistant(key){use cu_assistant_at(key,"");}
view cu_tool_request(key,body){
    row(cu_key(key,"-row"),align:"end"){
        text(key,text:body,width:-2,size:cu_body_size(),line_height:5,padding_x:18,padding_y:11,color:"#f5f8f2",background:"#354f38",radius:18);
    }
}
fn cu_action_indent(user){if user{return 0;}return cu_reply_gutter();}
fn cu_button_height(user){if user && cu_desktop(){return 24;}return 32;}
fn cu_action_row(key,user,count){if cu_desktop() && user && !count{return cu_key(key,"-user-tools");}return cu_key(key,"-actions");}
view cu_message_actions(key,card){
    let id=cj_int(card,"root_id");let count=cj_int(card,"reply_count");
    let user=h_equal(cj_text(card,"kind"),"user");
    row(cu_action_row(key,user,count),align:cu_message_align(user),padding_x:cu_action_indent(user),gap:5){
        if id{
            if count{
                if cu_desktop(){image(cu_key(key,"-reply-icon"),source:"resource:collie/reply",width:22,height:22);}
                else{text(cu_key(key,"-reply-icon"),text:"↪",size:19,color:"#c2edaa");}
                button(cu_key(key,"-thread"),text:cu_thread_label(count),description:"Open message thread",action:"open_thread",action_id:id,min_height:36,padding_x:4,size:16,color:"#c5efaa",font:"medium",radius:8);
                text(cu_key(key,"-reply-open"),text:"›",size:23,color:"#c5efaa");
            }else{
                if cu_desktop(){
                    row(cu_key(key,"-thread"),description:"Open message thread",action:"open_thread",action_id:id,min_height:cu_button_height(user),padding_x:5,radius:8){
                        image(cu_key(key,"-thread-mark"),source:"resource:drawable/collie_thread",width:21,height:21);
                    }
                }else{
                    image(cu_key(key,"-thread"),source:"resource:drawable/collie_thread",description:"Open message thread",action:"open_thread",action_id:id,width:42,height:42,padding:11);
                }
            }
        }
        if !user{
            if cu_desktop(){
                row(cu_key(key,"-copy"),description:"Copy reply",action:"copy",action_id:cu_copy_text(cj_text(card,"text")),min_height:32,padding_x:7,radius:8){
                    image(cu_key(key,"-copy-mark"),source:"resource:drawable/collie_copy",width:18,height:18);
                }
            }else{
                image(cu_key(key,"-copy"),source:"resource:drawable/collie_copy",description:"Copy reply",action:"copy",action_id:cu_copy_text(cj_text(card,"text")),width:42,height:42,padding:12);
            }
        }
    }
}
fn cu_message_align(user){if user{return "end";}return "start";}
// The quiet thread button doubles as the space after a user message.
fn cu_card_gap(user,card){
    if cu_desktop() && user && cj_int(card,"root_id") && !cj_int(card,"reply_count"){return 0;}
    return 4;
}
view cu_card(key,card){
    let kind=cj_text(card,"kind");let body=cj_text(card,"text");
    column(key,gap:cu_card_gap(h_equal(kind,"user"),card)){
        if h_len(cj_text(card,"day_label")){
            row(cu_key(key,"-day"),gap:20,padding_y:12,padding_x:12){
                column(cu_key(key,"-day-before"),height:1,weight:1,background:"#3a4b55");
                text(cu_key(key,"-day-label"),text:cj_text(card,"day_label"),size:16,color:"#a4b4bf");
                column(cu_key(key,"-day-after"),height:1,weight:1,background:"#3a4b55");
            }
        }
        if h_equal(kind,"image"){use cu_view_tile(cu_key(key,"-generated"),cu_observation(card));}
        if h_equal(kind,"source"){
            use cu_fold(cu_key(key,"-source"),"Show program",body,1);
        }else{
            if h_equal(kind,"result"){
                use cu_result(cu_key(key,"-result"),card);
            }else{
                if h_equal(kind,"user"){
                    row(cu_key(key,"-user-lane"),align:"end"){
                    column(cu_key(key,"-user"),width:-2,padding_x:18,padding_y:11,gap:10,background:"#354f38",radius:18){
                        if h_len(body){text(cu_key(key,"-body"),text:body,selectable:1,size:cu_body_size(),color:"#f5f8f2",line_height:5);}
                        each index in cu_indices(cu_array(card,"attachments"),0,4){use cu_file_tile(cu_key(key,cu_k("-file-",index)),j_at(cu_array(card,"attachments"),index),0,index);}
                    }}
                    if cj_int(card,"root_id"){use cu_message_actions(key,card);}
                }else{
                    if h_equal(kind,"assistant"){
                        use cu_assistant_at(key,cj_text(card,"local_stamp"));
                        row(cu_key(key,"-reply-row")){
                            column(cu_key(key,"-gutter"),width:cu_reply_gutter());
                            column(cu_key(key,"-reply"),gap:4,weight:1){
                                use cm_text(cu_key(key,"-body"),body,cu_body_size(),"#f3f5f6");
                            }
                        }
                        use cu_message_actions(key,card);
                    }else{
                        if h_equal(kind,"error") && login_required(body){
                            if cj_int(card,"latest") && !cj_int(card,"login_restored"){
                                column(cu_key(key,"-error"),padding:16,background:"#1a2529",radius:16){
                                    use cu_login_recovery(cu_key(key,"-login"));
                                }
                            }else{
                                if cj_int(card,"latest"){
                                    row(cu_key(key,"-restored"),gap:12){
                                        text(cu_key(key,"-ready"),text:"Signed in again.",weight:1,size:14,color:"#c5e3ae");
                                        if cj_int(card,"retry_id") && !cu_n("busy") && !cu_n("continuation"){
                                            button(cu_key(key,"-retry"),text:"Retry message",action:"retry_reply",action_id:cj_int(card,"retry_id"),min_height:42,padding_x:16,size:14,color:"#10151a",background:"#c5e3ae",radius:10);
                                        }
                                    }
                                }else{
                                    text(cu_key(key,"-interrupted"),text:"Reply interrupted. Sign-in was required.",size:13,color:"#a4b2b5");
                                }
                            }
                        }else{if h_equal(kind,"error"){
                            column(cu_key(key,"-error"),padding:16,gap:8,background:"#2b2023",radius:16){
                                text(cu_key(key,"-title"),text:"Something needs attention",size:13,color:"#f1aaa6",font:"medium");
                                text(cu_key(key,"-body"),text:body,size:14,color:"#e9c5c2",selectable:1);
                            }
                        }else{
                            if !h_equal(kind,"image") && !h_starts(body,"App-private workspace ready."){text(cu_key(key,"-info"),text:body,size:12,color:"#8e9d9f",align:"center");}
                        }}
                    }
                }
            }
        }
    }
}
fn cu_reply_gutter(){
    if cu_desktop() && cu_content_width()<320{return 0;}
    return cu_picture_size()+12;
}
