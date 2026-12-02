#include "VQwenKvCacheFp32.h"
#include <cstdint>
#include <iostream>
#include <random>
#include <stdexcept>

struct CacheTest {
    VQwenKvCacheFp32 m;
    std::mt19937 rng{3508};
    unsigned overlap = 0, faults_while_stalled = 0;
    static void check(bool condition, const char *message) {
        if (!condition) throw std::runtime_error(message);
    }
    void tick() {
        m.clk = 0; m.eval(); m.clk = 1; m.eval();
    }
    CacheTest() {
        m.reset = 1; m.start = m.store = m.load_valid = m.out_ready = 0;
        m.arready = m.rvalid = m.awready = m.wready = m.bvalid = 0;
        tick(); tick(); m.reset = 0; tick();
    }
    static uint32_t sample(unsigned pos, unsigned index) {
        return 0xcd000000 ^ (pos * 65537U + index * 257U);
    }
    void read(uint64_t base, unsigned n, int fault = -1, bool last_error = false) {
        const bool bad_address = (base & 255) || base + n * 1024ULL > (1ULL << 40);
        const unsigned expected_items = bad_address ? 0 : (fault < 0 ? n : unsigned(fault)) * 256;
        const unsigned expected_bursts = bad_address ? 0 : (fault < 0 ? n : unsigned(fault + 1)) * 4;
        const unsigned hold_position = fault > 0 ? fault - 1 : 0;
        m.start = 0; m.rvalid = 0; m.out_ready = 0; m.arready = 0; tick();
        check(m.start_ready, "cache did not return to idle");
        m.base_address = base; m.token_index = n - 1; m.start = 1; tick(); m.start = 0;
        unsigned bursts = 0, beat = 0, count = 0, held = 0;
        bool outstanding = false, offer = false, stalled = false;
        uint32_t previous_data = 0;
        unsigned previous_index = 0, previous_position = 0;
        for (unsigned cycle = 0; cycle < 30000; ++cycle) {
            m.arready = !outstanding && rng() % 4 != 0;
            if (outstanding && !offer && rng() % 3 != 0) offer = true;
            unsigned active_burst = bursts ? bursts - 1 : 0;
            unsigned pos = active_burst / 4, dim = (active_burst % 4) * 64 + beat * 4;
            bool bad_beat = fault >= 0 && pos == unsigned(fault) && active_burst % 4 == 1 && beat == 7;
            m.rvalid = offer;
            m.rresp = bad_beat && !last_error ? 2 : 0;
            m.rlast = (beat == 15) || (bad_beat && last_error);
            for (unsigned lane = 0; lane < 4; ++lane) m.rdata[lane] = sample(pos, dim + lane);
            m.out_ready = rng() % 3 != 0;
            if (m.out_valid && m.out_token == hold_position && m.out_index == 0 && held < 750) {
                m.out_ready = 0; ++held;
            }
            m.clk = 0; m.eval();
            if (stalled)
                check(m.out_valid && m.out_token == previous_position && m.out_index == previous_index &&
                      m.out_data == previous_data, "output changed while waiting for ready");
            stalled = m.out_valid && !m.out_ready;
            previous_data = m.out_data; previous_index = m.out_index; previous_position = m.out_token;
            bool ar = m.arvalid && m.arready, r = m.rvalid && m.rready;
            bool transfer = m.out_valid && m.out_ready;
            check(!m.awvalid && !m.wvalid, "write during read");
            if (ar) {
                check(!outstanding && bursts < expected_bursts && m.araddr == base + 256ULL * bursts &&
                      m.arlen == 15 && m.arsize == 4 && m.arburst == 1, "unexpected read command");
                check(bursts / 4 <= count / 256 + 1, "overwrote an unconsumed vector");
            }
            if (transfer) {
                check(count < expected_items && m.out_token == count / 256 && m.out_index == count % 256 &&
                      m.out_data == sample(count / 256, count % 256), "missing, duplicate, or faulty scalar");
                ++count;
            }
            overlap += r && transfer;
            faults_while_stalled += r && bad_beat && stalled;
            tick();
            if (ar) { ++bursts; outstanding = true; beat = 0; }
            if (r) { offer = false; if (++beat == 16) outstanding = false; }
            if (m.done) {
                check(!outstanding && !stalled && bursts == expected_bursts && count == expected_items,
                      "completion before all valid scalars and AXI beats");
                check(bool(m.error) == (bad_address || fault >= 0), "unexpected completion status");
                if (expected_items) check(held == 750, "backpressure scenario not reached");
                return;
            }
        }
        throw std::runtime_error("test timed out");
    }
};
int main(int argc, char **argv) {
    try {
        CacheTest t;
        t.read(0x100000, 9);
        for (int fault : {1, 5, 8}) {
            t.read(0x200000, 9, fault);
            t.read(0x300000, 9, fault, true);
            t.read(0x400000, 1);
        }
        t.read(0x100001, 2);
        t.read((1ULL << 40) - 1024, 2);
        t.read((1ULL << 40) - 1024, 1);
        bool prefetch = argc == 2 && std::string(argv[1]) == "prefetch";
        t.check((t.overlap != 0) == prefetch && t.faults_while_stalled == (prefetch ? 6U : 0U),
                "expected overlap and late fault behavior");
        std::cout << "KV_PROTOCOL_PASS cases=13 overlap_cycles=" << t.overlap
                  << " fault_responses_while_output_stalled=" << t.faults_while_stalled << "\n";
        return 0;
    } catch (const std::exception &e) { std::cerr << e.what() << "\n"; return 1; }
}
