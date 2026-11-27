/* Pure Flexscript UI host: independent globals/arena/JNI lock from agent execution.
 * Hosts both the immutable stock AOT UI (Safe Boot) and the bounded custom UI bytecode VM. */
extern long uh_entry(long, long, long, long);
typedef unsigned char B;
typedef unsigned long U;
static long raw(long n, long a, long b, long c, long d, long e, long f) {
    register long x8 __asm__("x8")=n,x0 __asm__("x0")=a,x1 __asm__("x1")=b,
        x2 __asm__("x2")=c,x3 __asm__("x3")=d,x4 __asm__("x4")=e,x5 __asm__("x5")=f;
    __asm__ volatile("svc #0":"+r"(x0):"r"(x8),"r"(x1),"r"(x2),"r"(x3),"r"(x4),"r"(x5):"memory");return x0;
}
static long now_ms(void) {
    long t[2];
    if (raw(113, 1, (long)t, 0, 0, 0, 0) < 0) return 0;
    return t[0] * 1000 + t[1] / 1000000;
}
static long length(const char *s){long n=0;while(s[n])n++;return n;}
static void copy(char *out,const char *in,long n){while(n-->0)*out++=*in++;}
static long load_i64(const B *p){
    U v=0;for(int i=0;i<8;i++)v|=((U)p[i])<<(i*8);return (long)v;
}
static void store_i64(B *p,long value){
    U v=(U)value;for(int i=0;i<8;i++)p[i]=(B)((v>>(i*8))&255);
}
static long checkpoint[13], heap, used;
static char diagnostic[512];
static long diagnostic_n;
static const char *problem;
__attribute__((returns_twice)) long uh_checkpoint(long *);
__attribute__((noreturn)) void uh_abort(long *);
__asm__(".text\n.hidden uh_checkpoint\n.type uh_checkpoint,%function\nuh_checkpoint:\n"
        "stp x19,x20,[x0]\nstp x21,x22,[x0,#16]\nstp x23,x24,[x0,#32]\nstp x25,x26,[x0,#48]\nstp "
        "x27,x28,[x0,#64]\nstp x29,x30,[x0,#80]\nmov x1,sp\nstr x1,[x0,#96]\nmov x0,#0\nret\n"
        ".hidden uh_abort\n.type uh_abort,%function\nuh_abort:\n"
        "ldp x19,x20,[x0]\nldp x21,x22,[x0,#16]\nldp x23,x24,[x0,#32]\nldp x25,x26,[x0,#48]\nldp "
        "x27,x28,[x0,#64]\nldp x29,x30,[x0,#80]\nldr x1,[x0,#96]\nmov sp,x1\nmov x0,#1\nret\n");
#define UI_HEAP 134217728L
#define UI_VM_STACK 524288L
#define UI_VM_LOCALS 4194304L
#define UI_VM_FRAMES 1024L
#define UI_VM_FUEL 50000000L
#define UI_VM_MAGIC 0x31495546434c4f43ULL
static void fail(const char *message){problem=message;uh_abort(checkpoint);}
static long allocate(long size){
    if(size<0 || size>UI_HEAP-used-8)fail("UI arena limit exceeded.");
    long p=heap+used;used+=(size+7)&~7L;return p;
}
static void record_diagnostic(const char *src,long n){
    if(n<0)return;
    long count=n;if(count>511-diagnostic_n)count=511-diagnostic_n;
    copy(diagnostic+diagnostic_n,src,count);diagnostic_n+=count;diagnostic[diagnostic_n]=0;
}
static long write_error(char *out,long capacity,const char *message){
    const char *head="{\"error\":\"";long n=length(head);copy(out,head,n);
    for(const char *p=message;*p && n<capacity-10;p++){
        unsigned char c=(unsigned char)*p;
        if(c=='"' || c=='\\')out[n++]='\\';
        if(c<32)out[n++]=' ';else out[n++]=(char)c;
    }
    out[n++]='"';out[n++]='}';return n;
}
static long callback(long number,long *args){
    if(number==1000)return allocate(args[0]);
    if(number==1 && args[0]==2){
        long n=args[2];if(n<0)return -22;
        record_diagnostic((const char *)args[1],n);return n;
    }
    if(number==60 || number==231)fail(diagnostic_n?diagnostic:"UI program rejected its input.");
    return -38; /* UI evaluation has no filesystem, network, process or device calls. */
}
long collie_ui_call(long op,const char *input,long size,char *out,long capacity,const char *unused){
    (void)unused;
    if(!input || !out || size<0 || size>8388608 || capacity<4096)return -22;
    heap=raw(222,0,UI_HEAP,3,34,-1,0);if(heap<0)return heap;
    used=16;diagnostic_n=0;diagnostic[0]=0;problem="UI evaluation failed.";
    long result=0;
    if(!uh_checkpoint(checkpoint)){
        long text=allocate(size+1);copy((char *)text,input,size);((char *)text)[size]=0;
        long packet[6];long value=uh_entry(op,text,(long)callback,(long)packet);long n=length((const char *)value);
        if(n>=capacity)fail("UI reply limit exceeded.");copy(out,(const char *)value,n);result=n;
    }else{
        result=write_error(out,capacity,problem);
    }
    raw(215,heap,UI_HEAP,0,0,0,0);heap=0;return result;
}
static U fnv1a_image(const B *image,long size){
    U sum=1469598103934665603ULL;
    for(long i=0;i<size;i++){
        B c=(i>=40 && i<48)?0:image[i];
        sum=(sum^(U)c)*1099511628211ULL;
    }
    return sum;
}
static long vm_alloc(long size,long *heap_used){
    if(size<0 || size>UI_HEAP-*heap_used)return -12;
    long rounded=(size+7)&~7L;
    if(rounded>UI_HEAP-*heap_used)return -12;
    long addr=*heap_used;*heap_used+=rounded;return addr;
}
static int vm_bounds(long ptr,long size,long heap_used){
    return ptr>=16 && size>=0 && ptr<=heap_used && size<=heap_used-ptr;
}
long collie_ui_vm_call(const B *image,long image_size,long op,const char *input,long size,char *out,long capacity){
    if(!image || !input || !out || image_size<64 || image_size>33554432 || size<0 || size>8388608 || capacity<4096)
        return -22;
    if((U)load_i64(image)!=UI_VM_MAGIC)return write_error(out,capacity,"Invalid custom UI image header.");
    long code_size=load_i64(image+8);
    long heap_init=load_i64(image+16);
    long func_count=load_i64(image+24);
    long entry_index=load_i64(image+32);
    U checksum=(U)load_i64(image+40);
    if(code_size<16 || code_size>16777216 || (code_size&15) ||
       heap_init<16 || heap_init>33554432 ||
       func_count<1 || func_count>65536 ||
       entry_index<0 || entry_index>=func_count ||
       64+code_size+heap_init+func_count*16!=image_size){
        return write_error(out,capacity,"Invalid custom UI image layout.");
    }
    if(fnv1a_image(image,image_size)!=checksum)
        return write_error(out,capacity,"Custom UI image checksum mismatch.");
    const B *code=image+64;
    const B *init_heap=code+code_size;
    const B *funcs=init_heap+heap_init;
    long total_map=UI_HEAP+UI_VM_STACK+UI_VM_LOCALS+UI_VM_FRAMES*40;
    long base=raw(222,0,total_map,3,34,-1,0);
    if(base<0)return base;
    B *vheap=(B *)base;
    long *vstack=(long *)(base+UI_HEAP);
    long *vlocals=(long *)(base+UI_HEAP+UI_VM_STACK);
    long *vframes=(long *)(base+UI_HEAP+UI_VM_STACK+UI_VM_LOCALS);
    diagnostic_n=0;diagnostic[0]=0;problem="Custom UI evaluation failed.";
    long result=0;
    if(!uh_checkpoint(checkpoint)){
        copy((char *)vheap,(const char *)init_heap,heap_init);
        long heap_used=heap_init;
        long input_ptr=vm_alloc(size+1,&heap_used);
        if(input_ptr<0)fail("Custom UI input allocation failed.");
        copy((char *)(vheap+input_ptr),input,size);
        vheap[input_ptr+size]=0;
        long sp=0,local_base=0,local_top=0,depth=0,pc=0,acc=0;
        long fuel=UI_VM_FUEL,steps=0,deadline=now_ms()+3000;
        int finished=0;
        /* Push (op, input_ptr) and enter uh_vm_entry(op, text). */
        vstack[sp++]=op;
        vstack[sp++]=input_ptr;
        {
            long fpc=load_i64(funcs+entry_index*16);
            long farity=load_i64(funcs+entry_index*16+8);
            if(farity!=2 || fpc<0 || fpc>code_size-16 || (fpc&15))fail("Invalid custom UI entry function.");
            if(load_i64(code+fpc)!=18)fail("Invalid custom UI entry prologue.");
            long slots=load_i64(code+fpc+8);
            if(slots<2 || slots>4096 || slots*8>UI_VM_LOCALS)fail("Invalid custom UI entry frame.");
            vframes[0]=-1;vframes[1]=0;vframes[2]=0;vframes[3]=0;vframes[4]=entry_index;
            vlocals[0]=vstack[0];vlocals[1]=vstack[1];
            for(long i=2;i<slots;i++)vlocals[i]=0;
            sp=0;local_base=0;local_top=slots;depth=1;pc=fpc+16;
        }
        while(!finished){
            if(fuel<=0)fail("Custom UI instruction budget exhausted.");
            if((steps&4095)==0 && now_ms()>=deadline)fail("Custom UI exceeded its time limit.");
            if(pc<0 || pc>code_size-16 || (pc&15))fail("Custom UI bytecode jump out of bounds.");
            long inst=load_i64(code+pc);
            long arg=load_i64(code+pc+8);
            pc+=16;fuel--;steps++;
            switch(inst){
            case 1: acc=arg; break;
            case 2:
                if(sp*8>=UI_VM_STACK)fail("Custom UI stack overflow.");
                vstack[sp++]=acc; break;
            case 3:
                if(arg<0 || arg>4095 || local_base+arg>=local_top)fail("Custom UI local read out of bounds.");
                acc=vlocals[local_base+arg]; break;
            case 4:
                if(arg<0 || arg>4095 || local_base+arg>=local_top)fail("Custom UI local write out of bounds.");
                vlocals[local_base+arg]=acc; break;
            case 5:
                if(!vm_bounds(arg,8,heap_used))fail("Custom UI global read out of bounds.");
                acc=load_i64(vheap+arg); break;
            case 6:
                if(!vm_bounds(arg,8,heap_used))fail("Custom UI global write out of bounds.");
                store_i64(vheap+arg,acc); break;
            case 21:
            case 22: {
                long idx=acc;
                if(inst==22){
                    long floor=vframes[(depth-1)*5+3];
                    if(sp<=floor)fail("Custom UI stack underflow.");
                    idx=vstack[--sp];
                }
                U span=((U)arg)>>32;
                U gbase=((U)arg)&0xffffffffUL;
                if(idx<0 || (U)idx>=span)fail("Custom UI global array index out of bounds.");
                long off=(long)(gbase+(U)idx*8);
                if(!vm_bounds(off,8,heap_used))fail("Custom UI global array access out of bounds.");
                if(inst==21)acc=load_i64(vheap+off);else store_i64(vheap+off,acc);
                break;
            }
            case 7: {
                long floor=vframes[(depth-1)*5+3];
                if(sp<=floor)fail("Custom UI stack underflow.");
                long a=vstack[--sp],b=acc;
                switch(arg){
                case 43: acc=(long)((U)a+(U)b); break;
                case 45: acc=(long)((U)a-(U)b); break;
                case 42: acc=(long)((U)a*(U)b); break;
                case 47:
                    if(!b || (a==(-9223372036854775807L-1) && b==-1))fail("Custom UI integer division trap.");
                    acc=a/b; break;
                case 37:
                    if(!b || (a==(-9223372036854775807L-1) && b==-1))fail("Custom UI integer modulo trap.");
                    acc=a%b; break;
                case 38: acc=a&b; break;
                case 124: acc=a|b; break;
                case 94: acc=a^b; break;
                case 265: acc=(long)(((U)a)<<(b&63)); break;
                case 266: acc=a>>(b&63); break;
                case 259: acc=(a==b); break;
                case 260: acc=(a!=b); break;
                case 60: acc=(a<b); break;
                case 62: acc=(a>b); break;
                case 261: acc=(a<=b); break;
                case 262: acc=(a>=b); break;
                default: fail("Unknown custom UI binary opcode.");
                }
                break;
            }
            case 8: {
                if(arg<0 || arg>=func_count || depth>=UI_VM_FRAMES)fail("Custom UI call depth exceeded.");
                long fpc=load_i64(funcs+arg*16);
                long farity=load_i64(funcs+arg*16+8);
                if(fpc<0 || fpc>code_size-16 || (fpc&15) || load_i64(code+fpc)!=18)fail("Invalid custom UI call target.");
                long slots=load_i64(code+fpc+8);
                long floor=vframes[(depth-1)*5+3];
                if(slots<farity || slots>4096 || sp-floor<farity || (local_top+slots)*8>UI_VM_LOCALS)
                    fail("Custom UI call frame overflow.");
                long *fr=vframes+depth*5;
                fr[0]=pc;fr[1]=local_base;fr[2]=local_top;fr[3]=sp-farity;fr[4]=arg;
                long new_base=local_top;
                for(long i=0;i<farity;i++)vlocals[new_base+i]=vstack[sp-farity+i];
                for(long i=farity;i<slots;i++)vlocals[new_base+i]=0;
                sp-=farity;local_base=new_base;local_top=new_base+slots;depth++;pc=fpc+16;
                break;
            }
            case 9: {
                if(!depth)fail("Custom UI frame underflow.");
                depth--;
                long *fr=vframes+depth*5;
                pc=fr[0];local_base=fr[1];local_top=fr[2];sp=fr[3];
                if(pc==-1)finished=1;
                break;
            }
            case 10: pc=arg; break;
            case 11: if(!acc)pc=arg; break;
            case 12: if(acc)pc=arg; break;
            case 13: acc=(acc!=0); break;
            case 14: acc=(long)(-(U)acc); break;
            case 15: acc=!acc; break;
            case 16: acc=~acc; break;
            case 17: {
                long floor=vframes[(depth-1)*5+3];
                if(arg==1 || arg==2){
                    if(sp<=floor)fail("Custom UI stack underflow.");
                    long ptr=vstack[--sp];long sz=(arg==1)?1:8;
                    if(!vm_bounds(ptr,sz,heap_used))fail("Custom UI memory read out of bounds.");
                    acc=(arg==1)?(long)vheap[ptr]:load_i64(vheap+ptr);
                }else if(arg==3 || arg==4){
                    if(sp-floor<2)fail("Custom UI stack underflow.");
                    long val=vstack[--sp],ptr=vstack[--sp];long sz=(arg==3)?1:8;
                    if(!vm_bounds(ptr,sz,heap_used))fail("Custom UI memory write out of bounds.");
                    if(arg==3)vheap[ptr]=(B)val;else store_i64(vheap+ptr,val);
                    acc=val;
                }else if(arg==5){
                    if(sp<=floor)fail("Custom UI stack underflow.");
                    long sz=vstack[--sp];
                    acc=vm_alloc(sz,&heap_used);
                    if(acc<0)fail("Custom UI arena limit exceeded.");
                }else if(arg==6){
                    if(sp-floor<7)fail("Custom UI stack underflow.");
                    long sf=vstack[--sp],se=vstack[--sp],sd=vstack[--sp],sc=vstack[--sp],sb=vstack[--sp],sa=vstack[--sp],sn=vstack[--sp];
                    (void)sd;(void)se;(void)sf;
                    if(sn==1 && sa==2){
                        if(sc<0 || !vm_bounds(sb,sc,heap_used))fail("Custom UI diagnostic buffer out of bounds.");
                        record_diagnostic((const char *)(vheap+sb),sc);
                        acc=sc;
                    }else if(sn==11){
                        acc=0;
                    }else if(sn==60 || sn==231){
                        fail(diagnostic_n?diagnostic:"Custom UI program rejected its input.");
                    }else{
                        acc=-38;
                    }
                }else if(arg>=7 && arg<=11){
                    long argc=(arg==7)?1:(arg==8)?2:7;
                    if(sp-floor<argc)fail("Custom UI stack underflow.");
                    sp-=argc;acc=0;
                }else{
                    fail("Unsupported custom UI builtin.");
                }
                break;
            }
            default: fail("Unsupported custom UI bytecode instruction.");
            }
        }
        if(acc<16 || acc>=heap_used)fail("Custom UI returned invalid reply pointer.");
        long n=0,max_n=heap_used-acc;
        while(n<max_n && vheap[acc+n])n++;
        if(n==max_n)fail("Custom UI reply is not NUL-terminated.");
        if(n>=capacity)fail("Custom UI reply limit exceeded.");
        copy(out,(const char *)(vheap+acc),n);
        result=n;
    }else{
        result=write_error(out,capacity,problem);
    }
    raw(215,base,total_map,0,0,0,0);
    return result;
}
static void *address(void *env,void *buffer){
    if(!buffer)return (void *)0;const void *const *t=*(const void *const **)env;
    return ((void *(*)(void *,void *))t[230])(env,buffer);
}
static long capacity(void *env,void *buffer){
    if(!buffer)return -1;const void *const *t=*(const void *const **)env;
    return ((long (*)(void *,void *))t[231])(env,buffer);
}
__attribute__((visibility("default"))) long
Java_org_flexscript_collie_MainActivity_nativeUiCall(void *env,void *clazz,void *input,long size,void *output){
    (void)clazz;if(size>capacity(env,input))return -22;
    return collie_ui_call(11,address(env,input),size,address(env,output),capacity(env,output),"");
}
__attribute__((visibility("default"))) long
Java_org_flexscript_collie_MainActivity_nativeUiVmCall(void *env,void *clazz,void *image,long image_size,long op,void *input,long size,void *output){
    (void)clazz;
    if(image_size<0 || image_size>capacity(env,image) || size<0 || size>capacity(env,input))return -22;
    return collie_ui_vm_call((const B *)address(env,image),image_size,op,address(env,input),size,address(env,output),capacity(env,output));
}
