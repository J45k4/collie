// Timings arrive as integer nanoseconds. Use binary64 for interpolation,
// ratios and resampling so small paired differences keep their sign.
import "qa-system.flex";
import "../../flexscript/lib/f64-math.flex";

global qr_mt=0;
global qr_index=624;
fn qr_ns(){
    let ts=h_take(16);h_assert(!syscall(228,1,ts,0,0,0,0),"No monotonic clock");
    return load64(ts)*1000000000+load64(ts+8);
}
fn qr_i(n){return f64_from_i64(n);}
fn qr_ratio(a,b){h_assert(b,"Zero denominator");return f64_div(qr_i(a),qr_i(b));}
fn qr_value(x){
    h_assert(f64_is_finite(x),"Non-finite measurement");
    let sign="";if f64_lt(x,0){sign="-";x=f64_sub(0,x);}
    let n=f64_to_i64_trunc(x);let frac=f64_to_i64_nearest(f64_mul(f64_sub(x,qr_i(n)),qr_i(1000000000)));
    if frac==1000000000{n=n+1;frac=0;}
    let s=h_cat(sign,h_int(n));
    if frac{
        let digits=h_int(1000000000+frac)+1;let end=9;while end && load8(digits+end-1)==48{end=end-1;}
        s=h_cat3(s,".",h_slice(digits,end));
    }
    return j_node(6,s);
}
fn qr_set(row,key,x){j_set(row,key,qr_value(x));return row;}
fn qr_json(values){
    let out=j_array();let i=0;
    while i<h_count(values){j_push(out,qr_value(h_at(values,i)));i=i+1;}return out;
}
fn qr_log(x){
    // Range-reduce by an exact power of two, then use the odd series
    // ln(m) = 2 atanh((m-1)/(m+1)). Its argument is at most 1/3.
    h_assert(f64_gt(x,0) && f64_is_finite(x),"Positive speed ratio expected");
    let power=((x>>52)&2047)-1023;let one=qr_i(1);
    let m=(x&0xfffffffffffff)|one;let z=f64_div(f64_sub(m,one),f64_add(m,one));
    let square=f64_mul(z,z);let value=z;let sum=z;let k=3;
    while k<=37{value=f64_mul(value,square);sum=f64_add(sum,f64_div(value,qr_i(k)));k=k+2;}
    return f64_add(f64_add(sum,sum),f64_mul(qr_i(power),0x3fe62e42fefa39ef));
}
fn qr_mean(values){
    let i=0;let total=0;let n=h_count(values);h_assert(n,"Empty sample");
    while i<n{total=f64_add(total,h_at(values,i));i=i+1;}return f64_div(total,qr_i(n));
}
fn qr_merge(values,tmp,start,end){
    if end<=start+1{return 0;}
    let mid=(start+end)/2;qr_merge(values,tmp,start,mid);qr_merge(values,tmp,mid,end);
    let i=start;let j=mid;let k=start;
    while k<end{
        if j==end || (i<mid && f64_le(load64(values+i*8),load64(values+j*8))){
            store64(tmp+k*8,load64(values+i*8));i=i+1;
        }else{store64(tmp+k*8,load64(values+j*8));j=j+1;}
        k=k+1;
    }
    h_copy(values+start*8,tmp+start*8,(end-start)*8);
}
fn qr_sort(values){
    let n=h_count(values);h_assert(n,"No measurements");qr_merge(values+8,h_take(n*8),0,n);return values;
}
// q is in thousandths (25, 500, 950, 975 or 990).
fn qr_percent(sorted,q){
    let pos=(h_count(sorted)-1)*q;let low=h_at(sorted,pos/1000);let fraction=pos%1000;if !fraction{return low;}
    let high=h_at(sorted,pos/1000+1);return f64_add(low,f64_mul(f64_sub(high,low),qr_ratio(fraction,1000)));
}
fn qr_copy(values){
    let n=h_count(values);let copy=h_vec_sized(n);h_copy(copy,values,(n+1)*8);return copy;
}
fn qr_summary(values){
    qr_sort(values);let item=qa_num(j_object(),"samples",h_count(values));
    qr_set(item,"median_ns",qr_percent(values,500));qr_set(item,"p95_ns",qr_percent(values,950));qr_set(item,"p99_ns",qr_percent(values,990));return item;
}
fn qr_array(array){
    let n=j_count(array);let v=h_vec_sized(n);let i=0;
    while i<n{
        let x=j_at(array,i);h_assert(j_kind(x)==1,"Expected integer timing sample");h_add_sized(v,qr_i(j_value(x)));i=i+1;
    }
    return v;
}
// MT19937 with a one-word seed and the 53-bit draws used by the existing
// resampling experiments. Draw complete runs, never individual frames.
fn qr_get(i){return load64(qr_mt+i*8);}
fn qr_put(i,n){store64(qr_mt+i*8,n&0xffffffff);}
fn qr_seed(seed){
    qr_mt=h_take(624*8);qr_index=624;qr_put(0,19650218);let i=1;
    while i<624{
        let a=qr_get(i-1);qr_put(i,1812433253*(a^(a>>30))+i);i=i+1;
    }
    let stage=0;i=1;
    while stage<2{
        let left=624-stage;
        while left{
            let a=qr_get(i-1);let x=a^(a>>30);
            if !stage{qr_put(i,(qr_get(i)^(x*1664525))+seed);}
            else{qr_put(i,(qr_get(i)^(x*1566083941))-i);}
            i=i+1;if i==624{qr_put(0,qr_get(623));i=1;}left=left-1;
        }
        stage=stage+1;
    }
    qr_put(0,0x80000000);
}
fn qr_next(){
    if qr_index>=624{
        let i=0;while i<624{
            let y=(qr_get(i)&0x80000000)|(qr_get((i+1)%624)&0x7fffffff);let z=qr_get((i+397)%624)^(y>>1);
            if y&1{z=z^0x9908b0df;}qr_put(i,z);i=i+1;
        }qr_index=0;
    }
    let x=qr_get(qr_index);qr_index=qr_index+1;x=x^(x>>11);x=x^((x<<7)&0x9d2c5680);x=x^((x<<15)&0xefc60000);
    return x^(x>>18);
}
fn qr_draw(n,choice){
    if choice{
        let k=1;while (1<<k)<=n{k=k+1;}let x=qr_next()>>(32-k);
        while x>=n{x=qr_next()>>(32-k);}return x;
    }
    let a=qr_next()>>5;let b=qr_next()>>6;let x=(a<<26)|b;
    if n<=1024{return (x*n)>>53;}
    return f64_to_i64_trunc(f64_mul(qr_ratio(x,9007199254740992),qr_i(n)));
}
fn qr_bootstrap(groups,choice){
    let count=h_count(groups);let estimates=h_vec_sized(10000);let n=0;
    while n<10000{
        let group=0;let combined=0;
        while group<count{
            let values=h_at(groups,group);let length=h_count(values);let total=0;let k=0;
            while k<length{total=f64_add(total,h_at(values,qr_draw(length,choice)));k=k+1;}
            combined=f64_add(combined,f64_div(total,qr_i(length)));group=group+1;
        }
        h_add_sized(estimates,f64_div(combined,qr_i(count)));n=n+1;
    }
    return qr_sort(estimates);
}
fn qr_bounds(row,estimates,discrete,geometric){
    let lo=qr_percent(estimates,25);let hi=qr_percent(estimates,975);
    if discrete{lo=h_at(estimates,249);hi=h_at(estimates,9749);}
    if geometric{lo=f64_exp(lo);hi=f64_exp(hi);}
    qr_set(row,"bootstrap_95_low",lo);qr_set(row,"bootstrap_95_high",hi);return lo;
}
fn qr_differences(values,seed,name,mean,discrete){
    let row=j_set(j_object(),name,qr_json(values));qr_set(row,mean,qr_mean(values));qr_seed(seed);
    let estimates=qr_bootstrap(h_args(values,0,0,0,0,0),0);qr_bounds(row,estimates,discrete,0);return row;
}
fn qr_equal_fields(left,right,names){
    let fields=qa_words(names);let i=0;
    while i<h_count(fields){
        let key=h_at(fields,i);h_assert(qa_same(j_need(left,key),j_need(right,key)),h_cat("Compared values differ in ",key));i=i+1;
    }
}
fn qr_self(){
    qr_seed(42);h_assert(qr_next()==2746317213 && qr_next()==478163327,"Resampling generator differs");
    qr_seed(42);h_assert(qr_draw(10,0)==6 && qr_draw(10,0)==0 && qr_draw(10,0)==2,"Resampling draws differ");
    let sample=qr_array(c_json("[4,1,2,3]"));let summary=qr_summary(sample);
    h_assert(h_equal(j_dump(j_need(summary,"median_ns")),"2.5") && h_equal(j_dump(j_need(summary,"p95_ns")),"3.85"),"Quantile interpolation differs");
    let x=qr_ratio(9,8);h_assert(h_equal(j_dump(qr_value(f64_exp(qr_log(x)))),"1.125"),"Geometric mean differs");
    let d=qr_differences(qr_array(c_json("[-2,2]")),81729,"values","mean",1);
    h_assert(h_equal(j_dump(j_need(d,"bootstrap_95_low")),"-2") && h_equal(j_dump(j_need(d,"bootstrap_95_high")),"2"),"Incorrect bootstrap bounds");
    return qa_pass("Seeded paired resampling, interpolated percentiles and geometric means");
}
