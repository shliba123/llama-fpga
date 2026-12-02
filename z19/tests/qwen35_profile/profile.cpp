#include "VPlatformTest.h"
#include "../qwen35_fp_test_math.h"
#include <algorithm>
#include <array>
#include <deque>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <vector>

extern "C" int measure_position(const void *, unsigned, unsigned, unsigned);
constexpr uint64_t csr_base = 0x500000000ULL;
constexpr unsigned max_beats = 3;  // 3 x 16 bytes at 200 MHz = 9.6 GB/s total.
constexpr unsigned ports = 5;
struct Burst { uint64_t address, first; unsigned length, beat; };
struct Writer { bool active = false, pending = false; uint64_t address = 0; unsigned beat = 0; };
struct Csr { bool aw, w, b, ar, r; unsigned bresp, rresp, data; };
struct Counts { uint64_t cycles = 0, read = 0, write = 0; };
struct Window {
    uint64_t logical, weight_size, state, state_size;
    std::vector<uint32_t> data, weights;
};
static VPlatformTest dut;
static Window memory[2];
static std::array<std::deque<Burst>, ports> queue;
static bool offered[ports] = {};
static Writer store[2];
static Counts totals[5];
static uint64_t cycle = 0;
static unsigned first_delay, state_delay;
static uint64_t linear_cycles[2][6] = {};

static void require(bool ok, const char *message) {
    if (!ok) throw std::runtime_error(message);
}
template <typename W> static uint64_t address40(const W &wide, unsigned core) {
    if (core == 0) return wide[0] | (uint64_t(wide[1] & 255) << 32);
    return (wide[1] >> 8) | (uint64_t(wide[2] & 65535) << 24);
}
static unsigned core_of(uint64_t physical) {
    require(physical >= 0x20000000 && physical < 0x60000000, "physical DDR address");
    return physical >= 0x40000000;
}
static uint64_t offset_of(unsigned core, uint64_t address) {
    return address - (core ? 0x40000000 : 0x20000000);
}
static uint32_t read_word(uint64_t address) {
    unsigned c = core_of(address);
    auto &m = memory[c];
    uint64_t offset = offset_of(c, address);
    if (offset < m.weight_size) return m.weights.empty() ? 0 : m.weights[offset / 4];
    return m.data.at((offset + m.logical - m.state) / 4);
}
static void save_word(unsigned c, uint64_t address, uint32_t data) {
    auto &m = memory[c];
    m.data.at((offset_of(c, address) + m.logical - m.state) / 4) = data;
}
static Csr tick() {
    auto &m = dut;
    m.arready = m.x_arready = m.p_arready = 0;
    m.rvalid = m.x_rvalid = m.p_rvalid = m.rlast = m.x_rlast = m.p_rlast = 0;
    m.rresp = m.x_rresp = m.p_rresp = m.bresp = 0;
    m.awready = m.wready = m.bvalid = 0;
    unsigned room = max_beats;
    for (bool held : offered) room -= held;
    for (unsigned i = 0; i < 7 && room; ++i) {
        unsigned p = (cycle + i) % 7;
        if (p < ports) {
            if (offered[p] || queue[p].empty() || queue[p].front().first > cycle) continue;
            offered[p] = true;
        } else {
            unsigned c = p - ports;
            if (!store[c].active || !(m.wvalid & (1U << c))) continue;
            m.wready |= 1U << c;
        }
        --room;
    }
    for (unsigned p = 0; p < ports; ++p) {
        auto &q = queue[p];
        unsigned c = p % 2;
        bool ready = q.size() < 12;
        if (p < 4) {
            (p < 2 ? m.arready : m.x_arready) |= ready << c;
            (p < 2 ? m.rvalid : m.x_rvalid) |= offered[p] << c;
        } else {
            m.p_arready = ready;
            m.p_rvalid = offered[p];
        }
        if (!offered[p]) continue;
        auto &b = q.front();
        bool last = b.beat + 1 == b.length;
        if (p < 4) (p < 2 ? m.rlast : m.x_rlast) |= last << c;
        else m.p_rlast = last;
        for (unsigned l = 0; l < 4; ++l) {
            uint32_t data = read_word(b.address + b.beat * 16 + l * 4);
            if (p < 4) (p < 2 ? m.rdata : m.x_rdata)[4 * c + l] = data;
            else m.p_rdata[l] = data;
        }
    }
    for (unsigned c = 0; c < 2; ++c) {
        m.awready |= (!store[c].active && !store[c].pending) << c;
        m.bvalid |= store[c].pending << c;
    }
    m.clk = 0;
    m.eval();
    Csr csr{bool(m.s_awvalid && m.s_awready), bool(m.s_wvalid && m.s_wready),
            bool(m.s_bvalid && m.s_bready), bool(m.s_arvalid && m.s_arready),
            bool(m.s_rvalid && m.s_rready), m.s_bresp, m.s_rresp, m.s_rdata};
    unsigned ar = (m.arready & m.arvalid) | ((m.x_arready & m.x_arvalid) << 2) | ((m.p_arready & m.p_arvalid) << 4);
    unsigned r = (m.rready & m.rvalid) | ((m.x_rready & m.x_rvalid) << 2) | ((m.p_rready & m.p_rvalid) << 4);
    unsigned w = m.wvalid & m.wready;
    auto &count = totals[m.stage];
    auto nr = __builtin_popcount(r), nw = __builtin_popcount(w);
    require(nr + nw <= max_beats, "aggregate DDR budget");
    ++count.cycles;
    if (m.stage == 1)
        for (unsigned c = 0; c < 2; ++c)
            ++linear_cycles[c][(m.linear_detail >> (c * 3)) & 7];
    count.read += nr * 16;
    count.write += nw * 16;
    for (unsigned p = 0; p < ports; ++p) {
        unsigned c = p % 2, mask = 1U << p;
        if (r & mask) {
            auto &b = queue[p].front();
            if (++b.beat == b.length) queue[p].pop_front();
            offered[p] = false;
        }
        if (ar & mask) {
            uint64_t addr = p == 4 ? m.p_araddr : address40(p < 2 ? m.araddr : m.x_araddr, c);
            unsigned len = p == 4 ? m.p_arlen : ((p < 2 ? m.arlen : m.x_arlen) >> (8 * c)) & 255;
            require((p == 4 || c == core_of(addr)) && !(addr & 15), "AXI read address");
            unsigned bank = core_of(addr);
            auto &window = memory[bank];
            bool linear_state = m.stage == 1 && p < 4 &&
                                window.logical + offset_of(bank, addr) >= window.state;
            unsigned delay = linear_state ? state_delay : first_delay;
            queue[p].push_back({addr, cycle + 1 + delay, len + 1, 0});
        }
    }
    for (unsigned c = 0; c < 2; ++c) {
        auto &b = store[c];
        unsigned mask = 1U << c;
        if (m.bvalid & m.bready & mask) b.pending = false;
        if (m.awvalid & m.awready & mask) {
            b.address = address40(m.awaddr, c);
            require(c == core_of(b.address) && ((m.awlen >> (8 * c)) & 255) == 15, "AXI write address");
            b.active = true;
            b.beat = 0;
        }
        if (w & mask) {
            require(((m.wstrb >> (16 * c)) & 65535) == 65535 && bool(m.wlast & mask) == (b.beat == 15), "AXI write length");
            for (unsigned l = 0; l < 4; ++l)
                save_word(c, b.address + b.beat * 16 + l * 4, m.wdata[4 * c + l]);
            if (++b.beat == 16) { b.active = false; b.pending = true; }
        }
    }
    m.clk = 1;
    m.eval();
    require(++cycle < 300000000, "runner timeout");
    return csr;
}
extern "C" void profile_copy(void *dst, uint64_t logical, unsigned bytes) {
    auto &b = memory[logical >= memory[1].logical];
    require(logical >= b.logical && logical - b.logical + bytes <= b.weight_size, "CPU weight address");
    if (b.weights.empty()) std::memset(dst, 0, bytes);
    else std::memcpy(dst, reinterpret_cast<const uint8_t *>(b.weights.data()) + (logical - b.logical), bytes);
}
extern "C" void token_complete(unsigned, unsigned id, unsigned logit) {
    static const char *stage[] = {"control_norm", "linear_attention", "full_attention", "mlp", "vocabulary_head"};
    std::cout << "token " << id << " " << logit << "\n";
    for (unsigned i = 0; i < 5; ++i)
        std::cout << stage[i] << " " << totals[i].cycles << " " << totals[i].read << " " << totals[i].write << "\n";
    const char *names[] = {"other", "projections", "convolution_state_dma", "recurrent_read", "recurrent_compute", "recurrent_write"};
    for (unsigned c = 0; c < 2; ++c)
        for (unsigned i = 0; i < 6; ++i) {
            std::cout << "linear " << c << " " << names[i] << " " << linear_cycles[c][i] << "\n";
            linear_cycles[c][i] = 0;
        }
    std::fill(std::begin(totals), std::end(totals), Counts{});
}
extern "C" void XTime_GetTime(uint64_t *time) { *time = cycle; }
extern "C" unsigned Xil_In32(uint64_t address) {
    dut.s_araddr = address - csr_base;
    dut.s_arvalid = dut.s_rready = 1;
    for (unsigned n = 0; n < 10000; ++n) {
        auto s = tick();
        if (s.ar) dut.s_arvalid = 0;
        if (s.r) { require(!s.rresp && !dut.s_arvalid, "CSR read"); dut.s_rready = 0; return s.data; }
    }
    throw std::runtime_error("CSR read timeout");
}
extern "C" void Xil_Out32(uint64_t address, unsigned value) {
    dut.s_awaddr = address - csr_base;
    dut.s_wdata = value;
    dut.s_wstrb = 15;
    dut.s_awvalid = dut.s_wvalid = dut.s_bready = 1;
    for (unsigned n = 0; n < 10000; ++n) {
        auto s = tick();
        if (s.aw) dut.s_awvalid = 0;
        if (s.w) dut.s_wvalid = 0;
        if (s.b) { require(!s.bresp && !dut.s_awvalid && !dut.s_wvalid, "CSR write"); dut.s_bready = 0; return; }
    }
    throw std::runtime_error("CSR write timeout");
}
int main(int argc, char **argv) {
    try {
        require(argc == 5 || argc == 7, "expected binary plan, position, first-beat delay, linear-state delay, optional two shards");
        std::ifstream input(argv[1], std::ios::binary);
        std::vector<char> plan(std::istreambuf_iterator<char>(input), {});
        require(plan.size() >= 76, "truncated plan");
        unsigned pos = std::stoul(argv[2]);
        first_delay = std::stoul(argv[3]);
        state_delay = std::stoul(argv[4]);
        for (unsigned c = 0; c < 2; ++c) {
            uint64_t header[4];
            std::memcpy(header, plan.data() + 12 + 32 * c, sizeof(header));
            auto &b = memory[c];
            b.logical = header[0]; b.weight_size = header[1]; b.state = header[2]; b.state_size = header[3];
            b.data.resize(b.state_size / 4);
            if (argc == 7) {
                b.weights.resize(b.weight_size / 4);
                std::ifstream file(argv[5 + c], std::ios::binary);
                require(bool(file.read(reinterpret_cast<char *>(b.weights.data()), b.weight_size)) &&
                        file.peek() == std::char_traits<char>::eof(), "weight shard size");
            }
        }
        dut.reset = 1; tick(); tick(); dut.reset = 0;
        for (unsigned i = 0; i < 100; ++i) tick();
        std::fill(std::begin(totals), std::end(totals), Counts{});
        require(measure_position(plan.data(), plan.size(), pos, argc == 7) == 0, "firmware failed");
        for (auto &q : queue) require(q.empty(), "missing read response");
        for (auto &b : store) require(!b.pending && !b.active, "missing write response");
        return 0;
    } catch (const std::exception &e) { std::cerr << e.what() << "\n"; return 1; }
}
