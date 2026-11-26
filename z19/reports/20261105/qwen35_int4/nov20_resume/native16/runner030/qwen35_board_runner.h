/* Board-resident layer scheduling. No golden vectors or diagnostic comparisons.
 * Plan/image IDs distinguish FP32 rows from audited INT4 dual-row stripes. */
#include <math.h>
struct runner_parameter { uint32_t kind, words; uint64_t address; const uint32_t *cached; };
struct runner_layer {
    uint32_t full, nparams[2];
    uint64_t norm[2], bases[10][2];
    const uint32_t *cached_norm[2];
    struct runner_parameter params[2][4];
};
static struct runner_layer runner_layers[24];
static uint64_t runner_embedding[2],runner_final_norm;
/* Small FP32 constants live in cached A53 RAM across generated tokens. */
static uint32_t runner_constants[520000];
static const uint32_t *runner_cached_final_norm;
static unsigned runner_cache_ready;
static uint32_t runner_hidden[1024],runner_input[1024],runner_tokens[1024],runner_logits[1024];
static uint64_t runner_times[1024];
static unsigned runner_plan_ready,runner_done,runner_error,runner_int4,runner_dma;
static unsigned runner_position,runner_layer_index,runner_input_count,runner_max_new,runner_generated,runner_phase;
#ifdef QWEN_PROFILE_RUNNER
static uint64_t runner_config_ticks,runner_compute_ticks,runner_readback_ticks;
#endif
static XTime runner_started,runner_finished,runner_engine_started;
static uint32_t runner_read_u32(const uint8_t **p){uint32_t v;memcpy(&v,*p,4);*p+=4;return v;}
static uint64_t runner_read_u64(const uint8_t **p){uint64_t v;memcpy(&v,*p,8);*p+=8;return v;}
static int runner_load_plan(const void *data,unsigned bytes){
    const uint8_t *p=data,*end=p+bytes;
    runner_plan_ready=0;runner_cache_ready=0;
    if(bytes<100)return -1;
    uint32_t magic=runner_read_u32(&p);
    if(magic!=0x35350402 && magic!=0x35350403)return -1;
    runner_int4=magic==0x35350403;
    uint32_t identity=Xil_In32(CSR+4);runner_dma=identity==0x51333533U;
    if(!runner_int4 || !runner_dma)return -1;
    if(runner_read_u32(&p)!=1024 || runner_read_u32(&p)!=24)return -1;
    for(unsigned c=0;c<2;c++){
        uint64_t wb=runner_read_u64(&p),wn=runner_read_u64(&p),sb=runner_read_u64(&p),sn=runner_read_u64(&p);
        if(wb!=(0x800000000ULL+((uint64_t)c<<31)) || !wn || !sn || wn>0x10000000ULL || sn>0x10000000ULL || sb<wb+wn || sb+sn>wb+0x10000000ULL)return -1;
    }
    for(unsigned c=0;c<2;c++){runner_embedding[c]=runner_read_u64(&p);if(!model_range(runner_embedding[c],4096))return -1;}
    runner_final_norm=runner_read_u64(&p);if(!model_range(runner_final_norm,4096))return -1;
    for(unsigned l=0;l<24;l++){
        struct runner_layer *v=&runner_layers[l];
        if(end-p<180)return -1;
        v->full=runner_read_u32(&p);if(v->full!=(l%4==3))return -1;
        for(unsigned n=0;n<2;n++){v->norm[n]=runner_read_u64(&p);if(!model_range(v->norm[n],4096))return -1;}
        for(unsigned s=0;s<10;s++)for(unsigned c=0;c<2;c++){
            v->bases[s][c]=runner_read_u64(&p);
            if((v->bases[s][c]&255) || !model_range(v->bases[s][c],256))return -1;
        }
        for(unsigned c=0;c<2;c++){
            if(end-p<4)return -1;
            v->nparams[c]=runner_read_u32(&p);if(v->nparams[c]!=(v->full?2U:4U))return -1;
            for(unsigned n=0;n<v->nparams[c];n++){
                if(end-p<16)return -1;
                struct runner_parameter *q=&v->params[c][n];q->kind=runner_read_u32(&p);q->words=runner_read_u32(&p);q->address=runner_read_u64(&p);
                const unsigned linear_kind[4]={7,4,5,6},linear_words[4]={12288,128,8,8};
                if(q->kind!=(v->full?4+n:linear_kind[n]) || q->words!=(v->full?256:linear_words[n]) || !model_range(q->address,q->words*4))return -1;
            }
        }
    }
    if(p!=end)return -1;
    runner_plan_ready=1;return 0;
}
/* Aligned and non-speculative A53 reads from the native DDR windows. */
static void native_copy(void *destination,uint64_t logical,unsigned bytes){
    const uintptr_t bank=(logical & (1ULL<<31)) ? 0x40000000 : 0x20000000;
    const uintptr_t address=bank+(logical & 0x0fffffff);
    volatile const uint64_t *source=(void *)(address & ~(uintptr_t)7);
    unsigned skip=address & 7;
    unsigned char *dst=destination;
    while(bytes){
        uint64_t word=*source++;
        for(;skip<8 && bytes;skip++,bytes--)*dst++=(unsigned char)(word>>(8*skip));
        skip=0;
    }
}
static uint32_t native_small_parameters[18*2*2*8];
static void runner_cache_constants(void){
    unsigned offset=0,small_offset=0;
    for(unsigned l=0;l<24;l++){
        struct runner_layer *v=&runner_layers[l];
        for(unsigned n=0;n<2;n++){
            v->cached_norm[n]=runner_constants+offset;
            if(!runner_dma)memcpy(runner_constants+offset,(const void *)(uintptr_t)v->norm[n],4096);
            offset+=1024;
        }
        for(unsigned c=0;c<2;c++)for(unsigned n=0;n<v->nparams[c];n++){
            struct runner_parameter *p=&v->params[c][n];p->cached=runner_constants+offset;
            if(p->words<128){
                p->cached=native_small_parameters+small_offset;
                native_copy(native_small_parameters+small_offset,p->address,p->words*4);
                small_offset+=p->words;
            }
            offset+=p->words;
        }
    }
    runner_cached_final_norm=runner_constants+offset;
    if(!runner_dma)memcpy(runner_constants+offset,(const void *)(uintptr_t)runner_final_norm,4096);
    runner_cache_ready=1;
}
static void runner_stream(unsigned kind,unsigned index,uint32_t data){Xil_Out32(CSR+0x10,index);Xil_Out32(CSR+0x20+4*kind,data);}
static void runner_base(unsigned slot,unsigned core,uint64_t base){Xil_Out32(CSR+0x110+16*slot+8*core,(uint32_t)base);Xil_Out32(CSR+0x114+16*slot+8*core,(uint32_t)(base>>32));}
static uint32_t runner_float_bits(float v){uint32_t bits;memcpy(&bits,&v,4);return bits;}
static uint64_t runner_embedding_address(unsigned token){
    unsigned row=token%124160;
    return runner_embedding[token/124160]+(runner_int4?
        (uint64_t)(row&1)*39731200+(uint64_t)(row>>1)*640:(uint64_t)row*4096);
}
static int runner_embedding_decode(const uint8_t *row){
    for(unsigned g=0;g<8;g++){
        float scale;memcpy(&scale,row+80*g,4);
        if(!isfinite(scale)||scale<0)return -1;
        for(unsigned i=4;i<16;i++)if(row[80*g+i])return -1;
        for(unsigned i=0;i<128;i++){
            unsigned nibble=(row[80*g+16+i/2]>>(4*(i&1)))&15;
            int code=nibble>=8?(int)nibble-16:(int)nibble;
            if(code==-8)return -1;
            runner_hidden[128*g+i]=runner_float_bits((float)code*scale);
        }
    }
    return 0;
}
static int runner_start(const void *data,unsigned bytes){
    const uint8_t *p=data;
    if(!runner_plan_ready || runner_active || bytes<12 || (Xil_In32(CSR)&9)!=8)return -1;
    unsigned count=runner_read_u32(&p),limit=runner_read_u32(&p),reserved=runner_read_u32(&p);
    if(reserved || !count || !limit || count>1024 || limit>1024 || count+limit-1>1024 || bytes!=12+count*4)return -1;
    for(unsigned i=0;i<count;i++){runner_input[i]=runner_read_u32(&p);if(runner_input[i]>=248320)return -1;}
    runner_input_count=count;runner_max_new=limit;runner_generated=0;runner_position=0;runner_layer_index=0;runner_phase=0;
#ifdef QWEN_PROFILE_RUNNER
    runner_config_ticks=runner_compute_ticks=runner_readback_ticks=0;
#endif
    runner_done=runner_error=0;runner_finished=0;XTime_GetTime(&runner_started);runner_active=1;return 0;
}
static void runner_launch(void){__asm__ volatile("dsb sy" ::: "memory");Xil_Out32(CSR,1);XTime_GetTime(&runner_engine_started);}
/* Image3 streams large FP32 constants from DDR on HP2. Completion owns all
 * accepted AXI reads; a timeout leaves runner ownership held until hardware idle. */
static int runner_stream_words(unsigned kind,unsigned index,uint64_t address,const uint32_t *data,unsigned words,unsigned mode){
    if(!runner_dma || words<128){for(unsigned i=0;i<words;i++)runner_stream(kind,index+i,data[i]);return 0;}
    Xil_Out32(CSR+0x100,mode|8);
    Xil_Out32(CSR+0x1b0,(uint32_t)address);Xil_Out32(CSR+0x1b4,(uint32_t)(address>>32));
    Xil_Out32(CSR+0x1b8,words);Xil_Out32(CSR+0x1bc,(kind<<20)|index);
    runner_launch();
    for(;;){
        unsigned status=Xil_In32(CSR);XTime now;XTime_GetTime(&now);
        if(status&2){
            if(status&4){runner_error=1;runner_phase=5;return -1;}
            Xil_Out32(CSR+0x100,mode);return 0;
        }
        if(now-runner_engine_started>30ULL*COUNTS_PER_SECOND){runner_error=2;runner_phase=5;return -1;}
    }
}
static void runner_step(void){
    if(!runner_active)return;
    XTime now;XTime_GetTime(&now);
    if(runner_phase==2 || runner_phase==4){
        unsigned status=Xil_In32(CSR);
        if(now-runner_engine_started>30ULL*COUNTS_PER_SECOND){runner_error=2;runner_phase=5;return;}
        if(!(status&2))return;
        if(status&4){runner_error=1;runner_phase=5;return;}
    }
    switch(runner_phase){
    case 0:{
        if(!runner_cache_ready)runner_cache_constants();
        unsigned token=runner_position<runner_input_count?runner_input[runner_position]:runner_tokens[runner_generated-1];
        uint64_t address=runner_embedding_address(token);
        if(!model_range(address,runner_int4?640:4096)){runner_error=3;runner_phase=5;return;}
        if(runner_int4){
            uint8_t row[640]; native_copy(row,address,sizeof row);
            if(runner_embedding_decode(row)){runner_error=3;runner_phase=5;return;}
        }else memcpy(runner_hidden,(const void *)(uintptr_t)address,4096);
        runner_layer_index=0;runner_phase=1;break;
    }
    case 1:{
        struct runner_layer *l=&runner_layers[runner_layer_index];
        unsigned mode=(l->full?2:0)|(runner_position==0?4:0)|(runner_position<<8);
        Xil_Out32(CSR+0x100,mode);
        for(unsigned s=0;s<10;s++)for(unsigned c=0;c<2;c++)runner_base(s,c,l->bases[s][c]);
        for(unsigned c=0;c<2;c++){
            for(unsigned n=0;n<l->nparams[c];n++){
                struct runner_parameter *p=&l->params[c][n];const uint32_t *w=p->cached;
                if(runner_stream_words(2,(c<<19)|(p->kind<<16),p->address,w,p->words,mode))return;
            }
            if(l->full)for(unsigned k=0;k<2;k++)for(unsigned i=0;i<64;i++){
                float frequency=powf(10000000.0f,-(float)((i%32)*2)/64.0f);
                float angle=(float)runner_position*frequency;
                runner_stream(2,(c<<19)|((6+k)<<16)|i,runner_float_bits(k?sinf(angle):cosf(angle)));
            }
        }
        for(unsigned n=0;n<2;n++){const uint32_t *w=l->cached_norm[n];if(runner_stream_words(1,n<<10,l->norm[n],w,1024,mode))return;}
        for(unsigned i=0;i<1024;i++)runner_stream(0,i,runner_hidden[i]);
#ifdef QWEN_PROFILE_RUNNER
        XTime configured;XTime_GetTime(&configured);runner_config_ticks+=configured-now;
#endif
        runner_launch();runner_phase=2;break;
    }
    case 2:
#ifdef QWEN_PROFILE_RUNNER
        runner_compute_ticks+=now-runner_engine_started;
#endif
        for(unsigned i=0;i<1024;i++)runner_hidden[i]=Xil_In32(CSR+0x1000+4*i);
#ifdef QWEN_PROFILE_RUNNER
        {XTime readback;XTime_GetTime(&readback);runner_readback_ticks+=readback-now;}
#endif
        if(++runner_layer_index<24)runner_phase=1;
        else if(runner_position+1<runner_input_count){runner_position++;runner_phase=0;}
        else runner_phase=3;
        break;
    case 3:{
        Xil_Out32(CSR+0x100,1);for(unsigned c=0;c<2;c++)runner_base(0,c,runner_embedding[c]);
        const uint32_t *gamma=runner_cached_final_norm;
        for(unsigned i=0;i<1024;i++)runner_stream(0,i,runner_hidden[i]);
        if(runner_stream_words(3,0,runner_final_norm,gamma,1024,1))return;
#ifdef QWEN_PROFILE_RUNNER
        XTime configured;XTime_GetTime(&configured);runner_config_ticks+=configured-now;
#endif
        runner_launch();runner_phase=4;break;
    }
    case 4:{
#ifdef QWEN_PROFILE_RUNNER
        runner_compute_ticks+=now-runner_engine_started;
#endif
        unsigned token=Xil_In32(CSR+8);if(token>=248320){runner_error=4;runner_phase=5;break;}
        runner_tokens[runner_generated]=token;runner_logits[runner_generated]=Xil_In32(CSR+12);runner_times[runner_generated]=now-runner_started;
        runner_generated++;
        if(token==248044 || runner_generated==runner_max_new){runner_finished=now;runner_done=1;runner_active=0;}
        else{runner_position++;runner_phase=0;}
        break;
    }
    default:
        // Never publish idle or allow memory mutation while failed DMA is live.
        if(!(Xil_In32(CSR)&1)){runner_finished=now;runner_active=0;runner_done=1;}
        break;
    }
}
