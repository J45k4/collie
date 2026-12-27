// Chat, general workers and compaction stay on Astra. Only the trusted
// specialist dispatcher selects the smaller, tool-free decision model.
fn collie_model(){return "gpt-6.3-astra";}
fn collie_model_label(){return "GPT-6.3 Astra · Persistent";}
fn collie_specialist(){return "gpt-6.1-terra";}
