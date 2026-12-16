// Password bytes never enter this view or the reducer. The desktop input
// adapter renders only a local mask and handles the submission privately.
fn cu_admin_height(request){
    // Leave room for the exact command, with a scrollable body on small displays.
    let width=cu_dialog_width()-68;
    let h=296+20*((h_len(cj_text(request,"argv"))*9)/width+(h_len(cj_text(request,"reason"))*8)/width);
    if cj_int(request,"phase")==3{h=h+90;}
    let limit=cu_n("viewport_height")-42;if limit>540{limit=540;}
    if h>limit{h=limit;}if h<270{h=270;}return h;
}
view admin_screen(){
    let request=cj_get(cu_state,"admin_request");let id=cj_int(request,"id");
    let phase=cj_int(request,"phase");let remote=h_equal(cj_text(request,"owner"),"phone");
    column("admin-wrap",height:-1){
        column("admin-top",weight:1);
        column("admin-panel",height:cu_admin_height(request),padding:20,gap:12,background:"#191f25",radius:18,border_width:1,border_color:"#384148"){
            text("admin-title",text:"Administrator approval",font:"medium",size:21,color:"#edf2ed");
            text("admin-machine",text:m_cat("Run as root   ·   ",cj_text(request,"machine")),size:14,color:"#e5c889");
            scroll("admin-details",weight:1){
                column("admin-body",gap:10){
                    text("admin-why",text:m_cat("Requested by Collie   ·   ",cj_text(request,"reason")),size:14,color:"#c4cecf");
                    text("admin-args",text:cj_text(request,"argv"),font:"monospace",size:14,padding:12,background:"#10151a",color:"#edf2ed",radius:10);
                    text("admin-warning",text:"Runs from /. Output will be shared with the model and saved in the requesting chat.",size:13,color:"#a4b2b5");
                }
            }
            if phase==3{
                if remote{
                    text("admin-phone",text:"Waiting for authentication on your paired phone…",size:14,color:"#c5e3ae");
                }else{
                    text("admin-password-label",text:"Enter your Linux password for sudo",size:14,color:"#edf2ed");
                    input("admin-password",text:"Password",description:"Password for sudo",value:"",action:"admin_secret",single_line:1,ime:"done",size:16,padding:12,color:"#edf2ed",hint_color:"#8e9d9f",background:"#10151a",radius:10);
                }
            }
            if phase==2{text("admin-running",text:"Waiting for sudo…",size:14,color:"#c5e3ae");}
            row("admin-buttons",gap:12){
                if phase==1{
                    button("admin-deny",text:"Deny",action:"admin_deny",action_id:id,min_height:46,weight:1,align:"center",size:15,color:"#edf2ed",background:"#283239",radius:10);
                    button("admin-approve",text:"Approve once",action:"admin_approve",action_id:id,min_height:46,weight:2,align:"center",size:15,color:"#10151a",background:"#c5e3ae",radius:10);
                }else{
                    button("admin-cancel",text:"Cancel",action:"admin_deny",action_id:id,min_height:46,weight:1,align:"center",size:15,color:"#edf2ed",background:"#283239",radius:10);
                    if phase==3 && !remote{
                        button("admin-submit",text:"Authenticate & run",action:"admin_submit",action_id:id,min_height:46,weight:2,align:"center",size:15,color:"#10151a",background:"#c5e3ae",radius:10);
                    }
                }
            }
        }
        column("admin-bottom",weight:1);
    }
}
