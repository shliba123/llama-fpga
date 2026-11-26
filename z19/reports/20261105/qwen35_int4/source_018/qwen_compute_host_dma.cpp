#include "VQwenComputeHost.h"
#include "verilated.h"
#include <cstdint>
#include <cstring>
#include <deque>
#include <random>
#include <cmath>
#include <iostream>
#include <stdexcept>
static uint32_t bits(float f){uint32_t u;std::memcpy(&u,&f,4);return u;}
static float number(uint32_t u){float f;std::memcpy(&f,&u,4);return f;}
extern "C" unsigned qwen_fp_mul(unsigned a,unsigned b){return bits(number(a)*number(b));}
extern "C" unsigned qwen_fp_add(unsigned a,unsigned b){return bits(number(a)+number(b));}
extern "C" unsigned qwen_fp_div(unsigned a,unsigned b){return bits(number(a)/number(b));}
extern "C" unsigned qwen_fp_exp(unsigned a){return bits(std::exp(number(a)));}
extern "C" unsigned qwen_fp_rsqrt(unsigned a){return bits(1.0f/std::sqrt(number(a)));}
extern "C" unsigned qwen_fp_log(unsigned a){return bits(std::log(number(a)));}
extern "C" double qwen_fp_to_real(unsigned a){return number(a);}
extern "C" unsigned qwen_fp_from_real(double a){return bits(float(a));}
template<class W>static uint64_t wide(const W&p,unsigned bit,unsigned width){uint64_t v=0;for(unsigned i=0;i<width;i++)v|=uint64_t((p[(bit+i)/32]>>((bit+i)%32))&1)<<i;return v;}
struct Burst{uint64_t a;unsigned len,index,ready;};
struct Sample{bool aw,w,b,ar,r;unsigned bresp,rresp,data;};
int main(int argc,char**argv){try{
 Verilated::commandArgs(argc,argv);VQwenComputeHost m;std::mt19937 rng(3547);std::deque<Burst> queue[5];bool offer[5]={};unsigned clocks=0,parameter_requests=0;bool permit_weights=false,inject=false;
 auto read=[&](unsigned p,uint64_t a)->uint32_t{
  if(p==4){if(a>=0x810000000ULL&&a<0x810001000ULL)return bits(.25f);if(a>=0x810001000ULL&&a<0x810002000ULL)return bits(2.0f);throw std::runtime_error("parameter address");}
  unsigned core=p%2,parity=p/2;uint64_t base=0x800000000ULL+uint64_t(core)*0x80000000ULL+uint64_t(parity)*40960;
  if(a<base||a>=base+40960)throw std::runtime_error("weight address");unsigned offset=a-base,row=2*(offset/640)+parity,within=offset%80;
  if(within==0)return bits(.5f);if(within<16)return 0;return core==1&&row==42?0x22222222:0;
 };
 auto tick=[&]()->Sample{
  m.arready=m.rvalid=m.rlast=m.rresp=0;m.x_arready=m.x_rvalid=m.x_rlast=m.x_rresp=0;m.p_arready=m.p_rvalid=m.p_rlast=m.p_rresp=0;
  for(unsigned p=0;p<5;p++){
   auto &q=queue[p];unsigned c=p%2;bool ready=q.size()<12&&rng()%4!=0;
   if(!q.empty()&&!offer[p]&&clocks>=q.front().ready&&rng()%3!=0)offer[p]=true;
   if(p<4){auto &ar=p<2?m.arready:m.x_arready;auto &rv=p<2?m.rvalid:m.x_rvalid;auto &rl=p<2?m.rlast:m.x_rlast;auto &rd=p<2?m.rdata:m.x_rdata;if(ready)ar|=1<<c;if(offer[p])rv|=1<<c;if(!q.empty()){if(q.front().index+1==q.front().len)rl|=1<<c;for(unsigned l=0;l<4;l++)rd[c*4+l]=read(p,q.front().a+q.front().index*16+l*4);}}
   else{m.p_arready=ready;m.p_rvalid=offer[p];m.p_rresp=inject&&offer[p]?2:0;if(!q.empty()){m.p_rlast=q.front().index+1==q.front().len;for(unsigned l=0;l<4;l++)m.p_rdata[l]=read(p,q.front().a+q.front().index*16+l*4);}}
  }
  m.clk=0;m.eval();Sample s{bool(m.s_awvalid&&m.s_awready),bool(m.s_wvalid&&m.s_wready),bool(m.s_bvalid&&m.s_bready),bool(m.s_arvalid&&m.s_arready),bool(m.s_rvalid&&m.s_rready),m.s_bresp,m.s_rresp,m.s_rdata};
  bool ar[5],r[5];uint64_t address[5];unsigned len[5];
  for(unsigned p=0;p<5;p++){unsigned c=p%2;if(p<4){ar[p]=(((p<2?m.arvalid:m.x_arvalid)&(p<2?m.arready:m.x_arready))>>c)&1;r[p]=(((p<2?m.rvalid:m.x_rvalid)&(p<2?m.rready:m.x_rready))>>c)&1;address[p]=wide(p<2?m.araddr:m.x_araddr,c*40,40);len[p]=(((p<2?m.arlen:m.x_arlen)>>(8*c))&255)+1;}else{ar[p]=m.p_arvalid&&m.p_arready;r[p]=m.p_rvalid&&m.p_rready;address[p]=m.p_araddr;len[p]=m.p_arlen+1;}
   if(ar[p]&&p<4&&!permit_weights)throw std::runtime_error("DMA command started compute engine");
  }
  m.clk=1;m.eval();clocks++;
  for(unsigned p=0;p<5;p++){if(r[p]){offer[p]=false;if(++queue[p].front().index==queue[p].front().len)queue[p].pop_front();if(p==4)inject=false;}if(ar[p]){queue[p].push_back({address[p],len[p],0,clocks+100});if(p==4)parameter_requests++;}}
  return s;
 };
 m.reset=1;m.s_awvalid=m.s_wvalid=m.s_arvalid=m.s_bready=m.s_rready=0;m.awready=m.wready=m.bvalid=m.bresp=0;tick();tick();m.reset=0;for(unsigned i=0;i<100;i++)tick();
 auto write=[&](unsigned a,uint32_t value,unsigned expected=0){m.s_awaddr=a;m.s_wdata=value;m.s_wstrb=15;m.s_awvalid=m.s_wvalid=m.s_bready=1;bool aw=false,w=false;for(unsigned n=0;;n++){if(n>10000)throw std::runtime_error("AXIL write timeout");auto s=tick();aw|=s.aw;w|=s.w;m.s_awvalid=!aw;m.s_wvalid=!w;if(s.b){if(!aw||!w||s.bresp!=expected)throw std::runtime_error("AXIL write response");break;}}m.s_bready=0;};
 auto reg=[&](unsigned a){m.s_araddr=a;m.s_arvalid=m.s_rready=1;bool ar=false;for(unsigned n=0;;n++){if(n>10000)throw std::runtime_error("AXIL read timeout");auto s=tick();ar|=s.ar;m.s_arvalid=!ar;if(s.r){if(!ar||s.rresp)throw std::runtime_error("AXIL read response");m.s_rready=0;return s.data;}}};
 auto wait=[&](bool error){for(unsigned n=0;n<100000;n++){unsigned status=reg(0);if(status&2){if(bool(status&4)!=error||status&1)throw std::runtime_error("command status");for(auto&q:queue)if(!q.empty())throw std::runtime_error("command finished with live DDR");return;}}throw std::runtime_error("command timeout");};
 if(reg(4)!=0x51333503)throw std::runtime_error("identity");
 auto dma=[&](unsigned kind,uint64_t a,unsigned words,bool fault){write(0x100,9);write(0x1b0,uint32_t(a));write(0x1b4,a>>32);write(0x1b8,words);write(0x1bc,kind<<20);inject=fault;write(0,1);if(words==1024&&!fault)write(0x1b8,4,2);wait(fault||words==7);};
 unsigned before=parameter_requests;dma(0,0x810000000ULL,7,false);if(parameter_requests!=before)throw std::runtime_error("invalid descriptor touched DDR");
 dma(0,0x810000000ULL,1024,true);dma(0,0x810000000ULL,1024,false);dma(3,0x810001000ULL,1024,false);
 write(0x100,1);for(unsigned c=0;c<2;c++){uint64_t a=0x800000000ULL+uint64_t(c)*0x80000000ULL;write(0x110+c*8,uint32_t(a));write(0x114+c*8,a>>32);}
 permit_weights=true;write(0,1);wait(false);if(reg(0x3c)!=16 || reg(0x38)!=0xd1000000U)throw std::runtime_error("diagnostic AXI fault missing");unsigned token=reg(8),logit=reg(12);
 if(token!=170||logit!=bits(2047.9375f)){std::cerr<<"token="<<token<<" logit="<<number(logit)<<std::endl;throw std::runtime_error("DMA-fed head result");}
 std::cout<<"QWEN_COMPUTE_HOST_DMA_PASS identity descriptor_reject busy_write_reject read_error_drain recovery vector_gamma head token="<<token<<" logit="<<number(logit)<<" cycles="<<clocks<<std::endl;return 0;
}catch(const std::exception&e){std::cerr<<e.what()<<std::endl;return 1;}}
