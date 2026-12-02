// Exercise both physical AXI ports with nonuniform weights, scale lanes and stalls.
#include "VQwenDenseDmaInt4Dual.h"
#include "qwen35_fp_test_math.h"
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <deque>
#include <stdexcept>
#include <vector>

static void check(bool ok, const char *message) {
    if (!ok) throw std::runtime_error(message);
}
static void store32(std::vector<uint8_t>& mem, size_t pos, uint32_t value) {
    std::memcpy(mem.data()+pos, &value, 4);
}
static int activation(unsigned i) { return int((i * 13 + i / 19) % 17) - 8; }
enum class Fault { none, reserved_scale, nonfinite_scale, rresp, rlast };
struct Burst { uint64_t address; unsigned left; };
struct Port {
    std::deque<Burst> pending;
    unsigned bytes = 0;
    bool presenting = false;
};
struct Test {
    static constexpr uint64_t base = 0x1234000f00ULL;
    VQwenDenseDmaInt4Dual d;
    uint32_t seed = 4815;
    unsigned random() { seed = 1664525U*seed + 1013904223U; return seed >> 16; }
    void tick() { d.clk=1; d.eval(); d.clk=0; d.eval(); }
    Test() {
        d.reset=1; d.clk=0; d.start=d.vector_valid=d.arready=d.rvalid=d.out_ready=0;
        d.eval(); tick(); tick(); d.reset=0; tick();
    }
    uint64_t address(unsigned p) const {
        if (p == 0) return d.araddr[0] | (uint64_t(d.araddr[1]&255)<<32);
        return (d.araddr[1]>>8) | (uint64_t(d.araddr[2]&65535)<<24);
    }
    void run(unsigned groups, unsigned rows, Fault fault) {
        const unsigned cols=128*groups, row_bytes=64*groups+16*((groups+3)/4);
        const unsigned span=row_bytes*rows/2, stride=(span+255)&~255U;
        std::vector<uint8_t> mem(2*stride,0);
        std::vector<uint32_t> expected;
        for(unsigned row=0;row<rows;row++) {
            float sum=0;
            for(unsigned g=0;g<groups;g++) {
                unsigned pkt=(row%2)*stride+(row/2)*row_bytes+(g/4)*272;
                float scale=float(1U<<((3*g+row)%4))*0.25f;
                store32(mem,pkt+(g%4)*4,bits(scale));
                int dot=0;
                for(unsigned i=0;i<128;i++) {
                    int code=int((i*7+i/11+row*5+g*2)%15)-7;
                    mem[pkt+16+(g%4)*64+i/2]|=(unsigned(code)&15)<<(4*(i%2));
                    dot+=activation(g*128+i)*code;
                }
                sum+=scale*dot;
            }
            expected.push_back(bits(sum));
        }
        if (fault==Fault::reserved_scale) {
            check(groups%4!=0,"fault requires a short final packet");
            store32(mem,(groups/4)*272+(groups%4)*4,1);
        } else if (fault==Fault::nonfinite_scale) {
            store32(mem,(groups/4)*272+((groups-1)%4)*4,0x7fc00001U);
        }
        d.rvalid=d.arready=d.out_ready=0;
        for(unsigned i=0;i<cols;i++) {
            d.vector_valid=1; d.vector_index=i; d.vector_data=bits(float(activation(i))); d.eval();
            for(unsigned n=0;!d.vector_ready;n++) {check(n<200,"vector ready");tick();}
            tick();
        }
        d.vector_valid=0; d.columns_minus_one=cols/4-1; d.rows_minus_one=rows-1; d.base_address=base;
        d.start=1; d.eval();
        for(unsigned n=0;!d.start_ready;n++) {check(n<200,"start ready");tick();}
        tick(); d.start=0;
        std::array<Port,2> ports;
        std::array<uint64_t,2> stalled_addr{};
        std::array<int,2> stalled_len{-1,-1};
        bool injected=false, output_stalled=false;
        uint32_t held_data=0, held_index=0;
        unsigned outputs=0;
        for(unsigned cycle=0;cycle<120000;cycle++) {
            d.arready=random()%4; d.rvalid=d.rlast=d.rresp=0;
            d.out_ready=cycle%991>380 && random()%4!=0;
            for(unsigned p=0;p<2;p++) {
                auto& port=ports[p];
                if (!port.pending.empty() && !port.presenting && random()%5) port.presenting=true;
                if (!port.presenting) continue;
                auto& b=port.pending.front();
                d.rvalid|=1U<<p; if(b.left==1)d.rlast|=1U<<p;
                if(!injected && p==0 && (fault==Fault::rresp || fault==Fault::rlast)) {
                    if(fault==Fault::rresp)d.rresp|=2;
                    else d.rlast^=1;
                }
                for(unsigned lane=0;lane<4;lane++) {
                    uint32_t value;
                    std::memcpy(&value,mem.data()+(b.address-base)+lane*4,4);
                    d.rdata[p*4+lane]=value;
                }
            }
            d.eval();
            if(d.done) {
                check(bool(d.error)==(fault!=Fault::none),"command error status");
                if (fault==Fault::none) {
                    check(outputs==rows,"row count");
                    for(const auto& p:ports)check(p.bytes==span,"physical stripe byte count");
                } else if(fault==Fault::reserved_scale || fault==Fault::nonfinite_scale) {
                    check((d.error_detail&((1U<<18)|(1U<<4)))==((1U<<18)|(1U<<4)),"header diagnostics");
                }
                for(const auto& p:ports)check(p.pending.empty(),"error completion before AXI drain");
                tick();
                return;
            }
            if(output_stalled)check(d.out_valid && d.out_data==held_data && d.out_index==held_index,"stalled output changed");
            output_stalled=d.out_valid && !d.out_ready && fault==Fault::none;
            held_data=d.out_data;held_index=d.out_index;
            if(d.out_valid && d.out_ready && fault==Fault::none) {
                check(outputs<rows && d.out_index==outputs && d.out_data==expected.at(outputs),"row result mismatch");
                outputs++;
            }
            for(unsigned p=0;p<2;p++) {
                auto& port=ports[p]; unsigned mask=1U<<p;
                unsigned len=(d.arlen>>(8*p))&255;
                if(stalled_len[p]>=0)check((d.arvalid&mask) && address(p)==stalled_addr[p] && int(len)==stalled_len[p],"stalled AR changed");
                stalled_len[p]=(d.arvalid&mask) && !(d.arready&mask) ? int(len) : -1;
                stalled_addr[p]=address(p);
                if(d.rvalid&d.rready&mask) {
                    auto& b=port.pending.front();
                    if(p==0)injected=true;
                    b.address+=16;
                    if(--b.left==0)port.pending.pop_front();
                    port.presenting=false;
                }
                if(d.arvalid&d.arready&mask) {
                    auto addr=address(p);
                    unsigned bytes=(len+1)*16;
                    check(addr==base+p*stride+port.bytes && bytes<=span-port.bytes,"AXI address or extent");
                    check((addr&4095)+bytes<=4096 && bytes<=256,"AXI burst crosses a boundary");
                    check(((d.arsize>>(3*p))&7)==4 && ((d.arburst>>(2*p))&3)==1,"AXI transfer type");
                    port.pending.push_back({addr,len+1});port.bytes+=bytes;
                }
            }
            tick();
        }
        throw std::runtime_error("DMA failed to complete");
    }
};

int main() {
    try {
        Test test;
        for(unsigned groups:{1,2,3,4,5,8,14,32}) test.run(groups,42,Fault::none);
        for(auto fault:{Fault::reserved_scale,Fault::nonfinite_scale,Fault::rresp,Fault::rlast}) {
            test.run(14,18,fault);
            test.run(5,18,Fault::none);
        }
        std::puts("COMPACT_DUAL_DMA_PASS groups=1,2,3,4,5,8,14,32 rows=408 ordered_stalls=pass faults_and_recovery=4");
    } catch(const std::exception& e) { std::fprintf(stderr,"%s\n",e.what());return 1; }
}
