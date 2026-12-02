#include "VQwenFullAttentionCached4.h"
#include "verilated.h"
#include <cstdint>
#include <cstring>
#include <fstream>
#include <vector>
#include <random>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include "qwen35_fp_test_math.h"

int main(int argc,char**argv){try{
 Verilated::commandArgs(argc,argv);std::vector<uint32_t>d,v,gates;uint32_t u;std::ifstream f(argv[1],std::ios::binary),vf(argv[2],std::ios::binary),gf(argv[3],std::ios::binary);while(f.read((char*)&u,4))d.push_back(u);while(vf.read((char*)&u,4))v.push_back(u);while(gf.read((char*)&u,4))gates.push_back(u);unsigned n=d.at(0);
 const unsigned capacity = argc > 4 ? std::stoul(argv[4]) : 1024;
 const unsigned read_latency = argc > 5 ? std::stoul(argv[5]) : 0;
 const unsigned fault_burst = argc > 7 ? std::stoul(argv[7]) : 0;
 if (fault_burst >= n * 8) throw std::runtime_error("fault burst outside request");
 const unsigned reads_on_fault = (fault_burst / 4 + 1) * 4;
 std::vector<uint32_t> first_output;
 if (!n || n > capacity || capacity > 16384) throw std::runtime_error("fixture capacity");
 const unsigned key_base = 0x100000;
 const unsigned cache_words = capacity * 256;
 const unsigned value_base = key_base + cache_words * 4;
 VQwenFullAttentionCached4 m;std::mt19937 rng(3526);std::vector<uint32_t>ram(cache_words*2,0xdeadbeef);
 for(unsigned i=0;i<n*256;i++){ram[i]=d[1025+i];ram[cache_words+i]=v[1+n*4+i];}
 for(unsigned i=0;i<256;i++){ram[(n-1)*256+i]=0;ram[cache_words+(n-1)*256+i]=0;}
 auto tick=[&](){m.clk=0;m.eval();m.clk=1;m.eval();};m.reset=1;m.start=0;m.query_valid=0;m.gate_valid=0;m.kv_valid=0;m.rvalid=0;m.bvalid=0;m.arready=0;m.awready=0;m.wready=0;m.out_ready=0;tick();tick();m.reset=0;double worst=0;
 for(unsigned run=0;run<4;run++){
  unsigned drain=0;while(!m.start_ready){tick();if(++drain>200)throw std::runtime_error("recovery timeout");}
  for(unsigned h=0;h<4;h++)for(unsigned i=0;i<256;i++){m.query_valid=1;m.query_head=h;m.query_index=i;m.query_data=d[1+h*256+i];tick();}m.query_valid=0;
  for(unsigned i=0;i<1024;i++){m.gate_valid=1;m.gate_index=i;m.gate_data=gates[1025+i];tick();}m.gate_valid=0;
  for(unsigned kind=0;kind<2;kind++)for(unsigned i=0;i<256;i++){m.kv_valid=1;m.kv_value=kind;m.kv_index=i;m.kv_data=kind?v[1+n*4+(n-1)*256+i]:d[1025+(n-1)*256+i];tick();}m.kv_valid=0;
  m.token_index=n-1;m.key_base=key_base;m.value_base=value_base;m.start=1;tick();m.start=0;
  bool reading=false,writing=false,offer=false,bpending=false;unsigned rb=0,wb=0,ra=0,wa=0,ars=0,aws=0,outputs=0,steps=0;
  unsigned first_data_cycle=0;
  while(true){
   if(++steps>3000000u+n*4000u)throw std::runtime_error("timeout");m.arready=!reading&&rng()%4!=0;m.awready=!writing&&!bpending&&rng()%3!=0;m.wready=writing&&rng()%3!=0;
   if(reading&&!offer&&steps>=first_data_cycle&&rng()%3!=0)offer=true;m.rvalid=offer;m.rlast=rb==15;m.rresp=(run==1 && ars==fault_burst+1 && rb==7)?2:0;for(unsigned l=0;l<4;l++)m.rdata[l]=ram[(ra+rb*4+l)%ram.size()];m.bvalid=bpending;m.bresp=run==2?2:0;m.out_ready=rng()%3!=0;m.clk=0;m.eval();
   bool ar=m.arvalid&&m.arready,aw=m.awvalid&&m.awready,r=m.rvalid&&m.rready,w=m.wvalid&&m.wready,b=m.bvalid&&m.bready;unsigned next_ra=(m.araddr-key_base)/4,next_wa=(m.awaddr-key_base)/4;
   if(ar&&(m.araddr!=(ars<n*4?key_base+ars*256:value_base+(ars-n*4)*256)||m.arlen!=15||m.arsize!=4))throw std::runtime_error("AR");
   if(aw&&(m.awaddr!=(aws<4?key_base+(n-1)*1024+aws*256:value_base+(n-1)*1024+(aws-4)*256)||m.awlen!=15||m.awsize!=4))throw std::runtime_error("AW");
   if(w){if(m.wstrb!=65535||bool(m.wlast)!=(wb==15))throw std::runtime_error("W");for(unsigned l=0;l<4;l++)ram.at(wa+wb*4+l)=m.wdata[l];}
   if(m.out_valid&&m.out_ready){if(run==1||run==2)throw std::runtime_error("fault output");unsigned index=(outputs%4)*256+outputs/4;if(m.out_index!=index)throw std::runtime_error("index");float actual=number(m.out_data),expected=number(gates[2049+index]);double err=std::abs(double(actual)-expected);worst=std::max(worst,err);if(!std::isfinite(actual)||err>3e-6+3e-5*std::abs(expected))throw std::runtime_error("output mismatch");outputs++;}
   if(m.out_valid&&m.out_ready){
    if(run==0)first_output.push_back(m.out_data);
    if(run==3 && m.out_data!=first_output.at(outputs-1))throw std::runtime_error("recovery output differs");
   }
   tick();if(ar){reading=true;offer=false;ra=next_ra;rb=0;ars++;first_data_cycle=steps+1+read_latency;}if(aw){writing=true;wa=next_wa;wb=0;aws++;}if(r){offer=false;if(++rb==16)reading=false;}if(w&&++wb==16){writing=false;bpending=true;}if(b)bpending=false;
   if(m.done){bool failed=run==1||run==2;if(bool(m.error)!=failed||reading||writing||bpending)throw std::runtime_error("status");if(ars!=(run==1?reads_on_fault:run==2?0:n*8)||aws!=(run==2?4:8)||outputs!=(failed?0:1024))throw std::runtime_error("counts");break;}
  }
  m.rvalid=0;m.bvalid=0;m.arready=0;m.awready=0;m.wready=0;m.out_ready=0;tick();
  std::cout<<"CACHED_RUN "<<run<<" cycles="<<steps<<"\n";
 }
 if(argc>6){
  std::ofstream file(argv[6],std::ios::binary);
  if(first_output.size()!=1024 || !file.write(reinterpret_cast<const char*>(first_output.data()),4096))
      throw std::runtime_error("could not write output vector");
 }
 std::cout<<"QWEN_FULL_ATTENTION_CACHED4_PASS tokens="<<n<<" read_write_errors=pass recovery=pass max_abs="<<worst<<"\n";return 0;
}catch(const std::exception&e){std::cerr<<e.what()<<"\n";return 1;}}
