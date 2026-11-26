#include "VQwenComputeHost.h"
#include "verilated.h"
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <vector>
#include <deque>
#include <random>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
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
template<class W> static void setwide(W& p,unsigned bit,unsigned width,uint64_t value){for(unsigned i=0;i<width;i++){uint32_t mask=uint32_t(1)<<((bit+i)%32);p[(bit+i)/32]=(p[(bit+i)/32]&~mask)|(((value>>i)&1)?mask:0);}}
template<class W> static uint64_t getwide(const W& p,unsigned bit,unsigned width){uint64_t value=0;for(unsigned i=0;i<width;i++)value|=uint64_t((p[(bit+i)/32]>>((bit+i)%32))&1)<<i;return value;}
struct Bank{bool reading=false,writing=false,offer=false,bpending=false;unsigned rb=0,len=16,wb=0,attn=0,mlp=0,state=0,aw=0;uint64_t ra=0,wa=0;};

struct Mapped {int fd=-1;size_t size=0;const uint32_t*data=nullptr;Mapped(const char*path){fd=open(path,O_RDONLY);if(fd<0)throw std::runtime_error("open weights");struct stat st;if(fstat(fd,&st))throw std::runtime_error("stat weights");size=st.st_size;void*p=mmap(nullptr,size,PROT_READ,MAP_PRIVATE,fd,0);if(p==MAP_FAILED)throw std::runtime_error("mmap weights");data=(const uint32_t*)p;}~Mapped(){if(data)munmap((void*)data,size);if(fd>=0)close(fd);}};
struct Parameter{uint32_t kind,words;uint64_t address;};
struct Layer{uint32_t full;uint64_t pre,post,bases[10][2];std::vector<Parameter>params[2];};
struct Burst{uint64_t a;unsigned len,index,ready;};
struct Sample{bool aw,w,b,ar,r;unsigned bresp,rresp,data;};
struct WriteBank{bool active=false,pending=false;uint64_t address=0;unsigned beat=0;};
int main(int argc,char**argv){try{
 Verilated::commandArgs(argc,argv);unsigned fault=std::getenv("QWEN_DIAG_FAULT")?std::atoi(std::getenv("QWEN_DIAG_FAULT")):0;bool isolated=argc==7&&std::string(argv[6])=="--isolated";bool measure=isolated||(argc==7&&std::string(argv[6])=="--measure");bool tolerance_failed=false;if(argc!=6&&!measure)throw std::runtime_error("plan golden core0 core1 output required");std::ifstream plan(argv[1],std::ios::binary),gf(argv[2],std::ios::binary);
 auto u32=[&](){uint32_t v;if(!plan.read((char*)&v,4))throw std::runtime_error("plan truncated");return v;};auto u64=[&](){uint64_t v;if(!plan.read((char*)&v,8))throw std::runtime_error("plan truncated");return v;};
 if(u32()!=0x35350403||u32()!=1024||u32()!=24)throw std::runtime_error("plan version");uint64_t weightbase[2],weightbytes[2],statebase[2],statebytes[2];for(unsigned c=0;c<2;c++){weightbase[c]=u64();weightbytes[c]=u64();statebase[c]=u64();statebytes[c]=u64();}uint64_t embed[2]={u64(),u64()},finalnorm=u64();(void)finalnorm;
 std::vector<Layer>layers(24);for(auto &l:layers){l.full=u32();l.pre=u64();l.post=u64();for(unsigned s=0;s<10;s++)for(unsigned c=0;c<2;c++)l.bases[s][c]=u64();for(unsigned c=0;c<2;c++){unsigned n=u32();for(unsigned i=0;i<n;i++)l.params[c].push_back({u32(),u32(),u64()});}}
 std::vector<uint32_t>gold;uint32_t word;while(gf.read((char*)&word,4))gold.push_back(word);if(gold.at(0)!=0x35350001)throw std::runtime_error("golden magic");unsigned tokens=gold.at(1);if(tokens>1024)throw std::runtime_error("context");size_t initialoff=4+tokens,ropeoff=initialoff+tokens*1024,expectedoff=ropeoff+tokens*128;
 if(gold.size()!=expectedoff+tokens*24*1024+gold[2])throw std::runtime_error("golden size");
 Mapped w0(argv[3]),w1(argv[4]);Mapped*weights[2]={&w0,&w1};std::vector<uint32_t>states[2];for(unsigned c=0;c<2;c++){if(weights[c]->size!=weightbytes[c])throw std::runtime_error("weight size");states[c].resize(statebytes[c]/4,0xdeadbeef);}
 auto read=[&](unsigned c,uint64_t addr)->uint32_t{if(addr>=weightbase[c]&&addr<weightbase[c]+weightbytes[c])return weights[c]->data[(addr-weightbase[c])/4];if(addr>=statebase[c]&&addr<statebase[c]+statebytes[c])return states[c].at((addr-statebase[c])/4);throw std::runtime_error("unmapped DDR");};
 VQwenComputeHost m;std::mt19937 rng(3548);std::deque<Burst> queue[5];bool offer[5]={};unsigned clocks=0,parameter_requests=0;bool permit_weights=false,inject=false;WriteBank wb[2];
 auto memoryread=[&](unsigned port,uint64_t address){if(fault==1 && port==0 && address==layers[0].bases[0][0]+4)return 1U;unsigned core=port==4?(address>=weightbase[1]):port%2;return read(core,address);};
 auto tick=[&]()->Sample{
  m.arready=m.rvalid=m.rlast=m.rresp=0;m.x_arready=m.x_rvalid=m.x_rlast=m.x_rresp=0;m.p_arready=m.p_rvalid=m.p_rlast=m.p_rresp=0;
  for(unsigned p=0;p<5;p++){
   auto &q=queue[p];unsigned c=p%2;bool ready=q.size()<12&&rng()%4!=0;
   if(!q.empty()&&!offer[p]&&clocks>=q.front().ready&&rng()%3!=0)offer[p]=true;
   if(p<4){auto &ar=p<2?m.arready:m.x_arready;auto &rv=p<2?m.rvalid:m.x_rvalid;auto &rl=p<2?m.rlast:m.x_rlast;auto &rd=p<2?m.rdata:m.x_rdata;if(ready)ar|=1<<c;if(offer[p])rv|=1<<c;if(!q.empty()){if(q.front().index+1==q.front().len)rl|=1<<c;for(unsigned l=0;l<4;l++)rd[c*4+l]=memoryread(p,q.front().a+q.front().index*16+l*4);}}
   else{m.p_arready=ready;m.p_rvalid=offer[p];m.p_rresp=inject&&offer[p]?2:0;if(!q.empty()){m.p_rlast=q.front().index+1==q.front().len;for(unsigned l=0;l<4;l++)m.p_rdata[l]=memoryread(p,q.front().a+q.front().index*16+l*4);}}
  }
  m.awready=m.wready=m.bvalid=m.bresp=0;
  for(unsigned c=0;c<2;c++){if(!wb[c].active&&!wb[c].pending&&rng()%4!=0)m.awready|=1<<c;if(wb[c].active&&rng()%3!=0)m.wready|=1<<c;if(wb[c].pending)m.bvalid|=1<<c;}
  if(fault==2 && offer[0])m.rresp|=2;
  m.clk=0;m.eval();Sample s{bool(m.s_awvalid&&m.s_awready),bool(m.s_wvalid&&m.s_wready),bool(m.s_bvalid&&m.s_bready),bool(m.s_arvalid&&m.s_arready),bool(m.s_rvalid&&m.s_rready),m.s_bresp,m.s_rresp,m.s_rdata};
  bool ar[5],r[5];uint64_t address[5];unsigned len[5];
  for(unsigned p=0;p<5;p++){unsigned c=p%2;if(p<4){ar[p]=(((p<2?m.arvalid:m.x_arvalid)&(p<2?m.arready:m.x_arready))>>c)&1;r[p]=(((p<2?m.rvalid:m.x_rvalid)&(p<2?m.rready:m.x_rready))>>c)&1;address[p]=getwide(p<2?m.araddr:m.x_araddr,c*40,40);len[p]=(((p<2?m.arlen:m.x_arlen)>>(8*c))&255)+1;}else{ar[p]=m.p_arvalid&&m.p_arready;r[p]=m.p_rvalid&&m.p_rready;address[p]=m.p_araddr;len[p]=m.p_arlen+1;}
   if(ar[p]&&p<4&&!permit_weights)throw std::runtime_error("DMA command started compute engine");
  }
  bool wa[2],ww[2],br[2];uint64_t addr[2];
  for(unsigned c=0;c<2;c++){
   wa[c]=((m.awvalid&m.awready)>>c)&1;ww[c]=((m.wvalid&m.wready)>>c)&1;br[c]=((m.bvalid&m.bready)>>c)&1;addr[c]=getwide(m.awaddr,c*40,40);
   if(wa[c]&&(!permit_weights||((m.awlen>>(8*c))&255)!=15||addr[c]<statebase[c]||addr[c]+256>statebase[c]+statebytes[c]))throw std::runtime_error("state AW");
   if(ww[c]){if(((m.wstrb>>(16*c))&65535)!=65535||bool((m.wlast>>c)&1)!=(wb[c].beat==15))throw std::runtime_error("state W");for(unsigned lane=0;lane<4;lane++)states[c].at((wb[c].address-statebase[c])/4+wb[c].beat*4+lane)=m.wdata[c*4+lane];}
  }
  m.clk=1;m.eval();clocks++;
  for(unsigned c=0;c<2;c++){if(wa[c]){wb[c].active=true;wb[c].address=addr[c];wb[c].beat=0;}if(ww[c]&&++wb[c].beat==16){wb[c].active=false;wb[c].pending=true;}if(br[c])wb[c].pending=false;}
  for(unsigned p=0;p<5;p++){if(r[p]){offer[p]=false;if(++queue[p].front().index==queue[p].front().len)queue[p].pop_front();if(p==4)inject=false;}if(ar[p]){queue[p].push_back({address[p],len[p],0,clocks+100});if(p==4)parameter_requests++;}}
  return s;
 };
 m.reset=1;m.s_awvalid=m.s_wvalid=m.s_arvalid=m.s_bready=m.s_rready=0;m.awready=m.wready=m.bvalid=m.bresp=0;tick();tick();m.reset=0;for(unsigned i=0;i<100;i++)tick();
 auto write=[&](unsigned a,uint32_t value,unsigned expected=0){m.s_awaddr=a;m.s_wdata=value;m.s_wstrb=15;m.s_awvalid=m.s_wvalid=m.s_bready=1;bool aw=false,w=false;for(unsigned n=0;;n++){if(n>10000)throw std::runtime_error("AXIL write timeout");auto s=tick();aw|=s.aw;w|=s.w;m.s_awvalid=!aw;m.s_wvalid=!w;if(s.b){if(!aw||!w||s.bresp!=expected)throw std::runtime_error("AXIL write response");break;}}m.s_bready=0;};
 auto reg=[&](unsigned a){m.s_araddr=a;m.s_arvalid=m.s_rready=1;bool ar=false;for(unsigned n=0;;n++){if(n>10000)throw std::runtime_error("AXIL read timeout");auto s=tick();ar|=s.ar;m.s_arvalid=!ar;if(s.r){if(!ar||s.rresp)throw std::runtime_error("AXIL read response");m.s_rready=0;return s.data;}}};
 auto wait=[&](bool error){for(unsigned n=0;n<1000000;n++){unsigned status=reg(0);if(status&2){if(bool(status&4)!=error||status&1)throw std::runtime_error("command status");for(auto&q:queue)if(!q.empty())throw std::runtime_error("command finished with live DDR");for(auto&w:wb)if(w.active||w.pending)throw std::runtime_error("command finished with live writes");return;}}throw std::runtime_error("command timeout");};
 if(reg(4)!=0x51333503)throw std::runtime_error("identity");
 auto dma=[&](unsigned kind,unsigned index,uint64_t address,unsigned words,unsigned mode){write(0x100,mode|8);write(0x1b0,uint32_t(address));write(0x1b4,address>>32);write(0x1b8,words);write(0x1bc,(kind<<20)|index);write(0,1);wait(false);write(0x100,mode);};
 std::ofstream output(argv[5],std::ios::binary);
 for(unsigned token=0;token<tokens;token++){
  std::vector<uint32_t>hidden(1024);for(unsigned i=0;i<1024;i++)hidden[i]=gold.at(initialoff+token*1024+i);
  for(unsigned layer=0;layer<24;layer++){
   auto &l=layers[layer];unsigned mode=(l.full?2:0)|(token==0?4:0)|(token<<8);write(0x100,mode);
   for(unsigned slot=0;slot<10;slot++)for(unsigned c=0;c<2;c++){uint64_t address=l.bases[slot][c];if(fault==4 && slot==0 && c==0)address++;write(0x110+16*slot+8*c,uint32_t(address));write(0x114+16*slot+8*c,address>>32);}
   for(unsigned c=0;c<2;c++){
    for(auto &p:l.params[c])dma(2,(c<<19)|(p.kind<<16),p.address,p.words,mode);
    if(l.full)for(unsigned k=0;k<2;k++)for(unsigned i=0;i<64;i++){write(0x10,(c<<19)|((6+k)<<16)|i);write(0x28,gold.at(ropeoff+token*128+k*64+i));}
   }
   dma(1,0,l.pre,1024,mode);dma(1,1024,l.post,1024,mode);
   for(unsigned i=0;i<1024;i++){write(0x10,i);write(0x20,fault==3 && i==0?0x7fc00000U:hidden[i]);}
   permit_weights=true;unsigned began=clocks;write(0,1);wait(fault!=0);permit_weights=false;
   for(unsigned i=0;i<12;i++)tick();
   if(fault){
    unsigned detail=reg(0x30), summary=reg(0x38), bus=reg(0x3c);
    unsigned mask=fault==1?16:fault==2?2:fault==3?8:64;
    if(fault==1 && !(detail&(1U<<18)))throw std::runtime_error("ingress header cause missing");
    if(!(detail&mask)||!(summary&1)||(fault==2 && !(bus&1)))throw std::runtime_error("diagnostic cause missing");
    std::cout<<"DIAG_FAULT_PASS fault="<<fault<<" detail="<<std::hex<<detail<<" summary="<<summary<<" bus="<<bus<<std::dec<<std::endl;
    m.reset=1;tick();tick();m.reset=0;for(unsigned i=0;i<16;i++)tick();
    if(reg(0x30)||reg(0x34)||reg(0x38)!=0xd1000000U||reg(0x3c))throw std::runtime_error("diagnostic reset did not clear");
    std::cout<<"DIAG_RESET_CLEAR_PASS"<<std::endl;return 0;
   }
   if(reg(0x30)||reg(0x34)||reg(0x38)!=0xd1000000U||reg(0x3c))throw std::runtime_error("false diagnostic event");
   double maxerr=0,err2=0,ref2=0;
   for(unsigned i=0;i<1024;i++){
    if((reg(0x30)|reg(0x34))&(1U<<18))throw std::runtime_error("false ingress header alarm");
    hidden[i]=reg(0x1000+4*i);float actual=number(hidden[i]),expected=number(gold.at(expectedoff+(token*24+layer)*1024+i));if(!std::isfinite(actual))throw std::runtime_error("nonfinite output");double e=double(actual)-expected;maxerr=std::max(maxerr,std::abs(e));err2+=e*e;ref2+=double(expected)*expected;
   }
   std::cout<<"HOST_DMA_DECODER token="<<token<<" layer="<<layer<<" cycles="<<clocks-began<<" max_abs="<<maxerr<<" rel_l2="<<std::sqrt(err2/ref2)<<std::endl;
  }
  output.write((char*)hidden.data(),hidden.size()*4);output.flush();
 }
 std::cout<<"QWEN_HOST_DMA_DECODER_COMPLETE tokens="<<tokens<<" parameter_bursts="<<parameter_requests<<" compare_final_bits_required\n";return 0;
}catch(const std::exception&e){std::cerr<<e.what()<<std::endl;return 1;}}
