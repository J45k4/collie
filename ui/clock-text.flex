// Local Linux shortcuts. Parse the entire user message before changing a clock.
// Unknown phrases, requests for instructions, and message content stay in chat.
import "model.flex";
fn clock_word(words,index){if index<0 || index>=h_count(words){return "";}return h_at(words,index);}
fn clock_number(word){
    let n=h_len(word);if !n || n>5{return -1;}
    let i=0;let value=0;
    while i<n{let c=load8(word+i);if c<48 || c>57{return -1;}value=value*10+c-48;i=i+1;}
    return value;
}
fn clock_token(words,word){
    if h_len(word){h_add(words,word);}return 0;
}
fn clock_words(text){
    let words=h_vec();let i=0;let start=0;
    while load8(text+i){
        let c=load8(text+i);
        if c==32 || c==9 || c==58 || c==45{
            if c==45 && (i==start || load8(text+i+1)<97 || load8(text+i+1)>122){return h_vec();}
            clock_token(words,h_slice(text+start,i-start));
            if c==58{h_add(words,":");}
            start=i+1;
        }else if c>=97 && c<=122 && i>start && load8(text+i-1)>=48 && load8(text+i-1)<=57{
            clock_token(words,h_slice(text+start,i-start));start=i;
        }
        i=i+1;
    }
    clock_token(words,h_slice(text+start,i-start));return words;
}
fn clock_digits(words,first){
    let numbers=h_vec();
    let values=j_parse("[\"zero\",\"one\",\"two\",\"three\",\"four\",\"five\",\"six\",\"seven\",\"eight\",\"nine\",\"ten\",\"eleven\",\"twelve\",\"thirteen\",\"fourteen\",\"fifteen\",\"sixteen\",\"seventeen\",\"eighteen\",\"nineteen\",\"twenty\",\"thirty\",\"forty\",\"fifty\",\"sixty\",\"seventy\",\"eighty\",\"ninety\"]");
    let i=first;
    while i<h_count(words){
        let word=h_at(words,i);let j=0;
        while j<j_count(values) && !h_equal(j_value(j_at(values,j)),word){j=j+1;}
        if j<j_count(values){
            let value=j;
            if j>=20{
                value=(j-18)*10;let k=1;
                while k<=9 && !h_equal(j_value(j_at(values,k)),clock_word(words,i+1)){k=k+1;}
                if k<=9{value=value+k;i=i+1;}
            }
            // Emit into the normalized token stream, preserving unit boundaries.
            h_add(numbers,m_int(value));
        }else{h_add(numbers,word);}
        i=i+1;
    }
    return numbers;
}
fn clock_unit(word){
    if h_equal(word,"s") || h_equal(word,"sec") || h_equal(word,"secs") || h_equal(word,"second") || h_equal(word,"seconds"){return 1;}
    if h_equal(word,"m") || h_equal(word,"min") || h_equal(word,"mins") || h_equal(word,"minute") || h_equal(word,"minutes"){return 60;}
    if h_equal(word,"h") || h_equal(word,"hr") || h_equal(word,"hrs") || h_equal(word,"hour") || h_equal(word,"hours"){return 3600;}
    return 0;
}
fn clock_duration(words,n){
    let i=0;let total=0;let prior=86400;
    while i<n{
        let number=clock_word(words,i);let amount=clock_number(number);
        let half=h_equal(number,"half") && h_equal(clock_word(words,i+1),"an");
        if half{amount=1;i=i+1;}
        if h_equal(number,"a") || h_equal(number,"an"){amount=1;}
        let scale=clock_unit(clock_word(words,i+1));
        if amount<=0 || !scale || scale>=prior{return 0;}
        let part=amount*scale;if half{if scale!=3600{return 0;}part=1800;}
        total=total+part;if total>86400{return 0;}
        prior=scale;i=i+2;
        if h_equal(clock_word(words,i),"and"){i=i+1;if i>=n{return 0;}}
    }
    if i!=n{return 0;}return total;
}
fn clock_day(word){if h_equal(word,"today"){return 1;}if h_equal(word,"tomorrow"){return 2;}return 0;}
fn clock_phrase(text){
    let t=cu_lower(text);
    if h_starts(t,"hey collie"){t=t+4;}
    if h_starts(t,"collie, "){t=t+8;}else if h_starts(t,"collie "){t=t+7;}
    let direct=0;
    if h_starts(t,"can you "){direct=1;t=t+8;}
    else if h_starts(t,"could you ") || h_starts(t,"would you "){direct=1;t=t+10;}
    if h_starts(t,"please "){t=t+7;}else if h_starts(t,"please, "){t=t+8;}
    let n=h_len(t);if !n{return "";}
    let last=load8(t+n-1);if last==46 || last==33 || (direct && last==63){t=h_slice(t,n-1);n=n-1;}
    if n>=7 && h_equal(t+n-7," please"){
        n=n-7;if n && load8(t+n-1)==44{n=n-1;}t=h_slice(t,n);
    }
    return t;
}
fn clock_command(text){
    let n=h_len(text);if !n || n>160 || h_has(text,"\n") || h_has(text,"\r"){return 0;}
    let t=clock_phrase(text);
    let words=clock_words(t);let i=0;let first=clock_word(words,i);let alarm=0;let suffix=0;
    if h_equal(first,"/alarm") || h_equal(first,"/timer") || h_equal(first,"timer"){
        alarm=h_equal(first,"/alarm");i=i+1;
    }else if h_equal(first,"wake") && h_equal(clock_word(words,1),"me"){
        alarm=1;i=2;if h_equal(clock_word(words,i),"up"){i=i+1;}
    }else if h_equal(first,"start") || h_equal(first,"set") || h_equal(first,"create"){
        i=1;if h_equal(clock_word(words,i),"me"){i=i+1;}
        if h_equal(clock_word(words,i),"a") || h_equal(clock_word(words,i),"an"){i=i+1;}
        if h_equal(clock_word(words,i),"alarm"){alarm=1;i=i+1;}
        else if h_equal(clock_word(words,i),"timer"){i=i+1;}
        else if h_equal(clock_word(words,h_count(words)-1),"timer"){suffix=1;}
        else{return 0;}
    }else{return 0;}
    let next=clock_word(words,i);
    if h_equal(next,"for") || h_equal(next,"at"){i=i+1;}
    let nums=clock_digits(words,i);n=h_count(nums)-suffix;
    let cmd=cu_command("set_clock");j_set(cmd,"text",j_string(text));
    if !alarm{
        let seconds=clock_duration(nums,n);if !seconds{return 0;}
        j_set(cmd,"seconds",j_int(seconds));return cmd;
    }
    i=0;let day=clock_day(clock_word(nums,i));
    if day{i=i+1;if h_equal(clock_word(nums,i),"at"){i=i+1;}}
    let hour=clock_number(clock_word(nums,i));let minute=0;i=i+1;
    if hour<0 || hour>23{return 0;}
    let explicit=h_equal(first,"/alarm") || hour==0 || hour>12;
    if h_equal(clock_word(nums,i),":"){
        i=i+1;if h_len(clock_word(nums,i))!=2{return 0;}
        minute=clock_number(clock_word(nums,i));i=i+1;explicit=1;
    }else if h_equal(clock_word(nums,i),"oh") && h_len(clock_word(nums,i+1))==1{
        minute=clock_number(clock_word(nums,i+1));i=i+2;explicit=1;
    }else if clock_number(clock_word(nums,i))>=0{
        minute=clock_number(clock_word(nums,i));i=i+1;explicit=1;
    }
    if minute<0 || minute>59{return 0;}
    let ampm=clock_word(nums,i);
    if h_equal(ampm,"am") || h_equal(ampm,"pm") || h_equal(ampm,"a.m") || h_equal(ampm,"p.m") || h_equal(ampm,"a.m.") || h_equal(ampm,"p.m."){
        if !hour || hour>12{return 0;}
        hour=hour%12;if load8(ampm)==112{hour=hour+12;}i=i+1;explicit=1;
    }
    if !day && clock_day(clock_word(nums,i)){day=clock_day(clock_word(nums,i));i=i+1;}
    if i!=n{return 0;}
    if !explicit{return cu_command("ask_clock_time");}
    j_set(cmd,"hour",j_int(hour));j_set(cmd,"minute",j_int(minute));j_set(cmd,"day",j_int(day));
    return cmd;
}
