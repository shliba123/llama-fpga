#include "VQwenLinearStateDma.h"
#include <algorithm>
#include <cstdint>
#include <deque>
#include <iostream>
#include <random>
#include <stdexcept>

static void check(bool ok, const char *message) {
    if (!ok) throw std::runtime_error(message);
}
static uint32_t word(unsigned index, unsigned lane) {
    return 0xbe350000U ^ (index * 65537U + lane);
}
struct Test {
    VQwenLinearStateDma m;
    std::mt19937 rng{3535};
    unsigned bursts, peak = 0;
    explicit Test(unsigned n): bursts(n) {
        m.reset = 1;
        m.start = m.rvalid = m.arready = m.awready = m.bvalid = m.wready = 0;
        m.local_write_ready = 0;
        tick(); tick(); m.reset = 0; tick();
    }
    void tick() {
        m.clk = 0; m.eval();
        unsigned index = m.local_read_index;  // synchronous read port
        m.clk = 1; m.eval();
        for (unsigned l = 0; l < 4; ++l) m.local_read_data[l] = word(index, l);
    }
    void command(bool store, uint64_t base) {
        m.rvalid = m.arready = m.awready = m.bvalid = m.wready = m.local_write_ready = 0;
        m.start = 0; tick();
        check(m.start_ready, "next command was not accepted");
        m.start = 1; m.base_address = base; m.store = store; tick();
        m.start = 0; m.base_address = 0; m.store = !store;
    }
    void read(uint64_t base, int bad_burst, bool bad_last, unsigned delay, unsigned depth) {
        command(false, base);
        std::deque<unsigned> ready;
        unsigned issued = 0, accepted = 0;
        bool offer = false, ar_stalled = false;
        uint64_t previous_ar = 0;
        const bool invalid = (base & 255) || base + bursts * 256ULL > (1ULL << 40);
        for (unsigned cycle = 0; cycle < 150000; ++cycle) {
            unsigned beat = accepted % 16;
            unsigned index = accepted / 16;
            m.arready = ready.size() < depth && rng() % 4;
            if (!ready.empty() && cycle >= ready.front() && rng() % 4) offer = true;
            m.rvalid = offer;
            bool fault = int(index) == bad_burst && beat == 7;
            m.rresp = fault && !bad_last ? 2 : 0;
            m.rlast = (beat == 15) || (fault && bad_last);
            for (unsigned l = 0; l < 4; ++l) m.rdata[l] = word(accepted, l);
            m.local_write_ready = cycle % 173 >= 36 && rng() % 3;
            m.clk = 0; m.eval();
            if (ar_stalled) check(m.arvalid && m.araddr == previous_ar, "AR changed under backpressure");
            ar_stalled = m.arvalid && !m.arready;
            previous_ar = m.araddr;
            bool ar = m.arvalid && m.arready, r = m.rvalid && m.rready;
            check(!m.awvalid && !m.wvalid && !m.bready, "write traffic in read command");
            check(bool(m.local_write_valid && m.local_write_ready) == r, "local write handshake");
            if (m.local_write_valid) {
                check(m.local_write_index == accepted, "local RAM index");
                for (unsigned l = 0; l < 4; ++l)
                    check(m.local_write_data[l] == word(accepted, l), "local RAM data");
            }
            if (ar) check(issued < bursts && m.araddr == base + issued * 256ULL &&
                          m.arlen == 15 && m.arsize == 4 && m.arburst == 1, "read geometry");
            tick();
            if (r) { ++accepted; offer = false; if (beat == 15) ready.pop_front(); }
            if (ar) { ++issued; ready.push_back(cycle + 1 + delay); }
            peak = std::max(peak, unsigned(ready.size()));
            check(ready.size() <= 4, "more than four outstanding reads");
            if (m.done) {
                check(bool(m.error) == (invalid || bad_burst >= 0), "read error status");
                check(ready.empty() && !ar_stalled && issued == (invalid ? 0 : bursts) &&
                      accepted == issued * 16, "early read completion");
                return;
            }
        }
        throw std::runtime_error("read timeout");
    }
    void write(bool fail) {
        constexpr uint64_t base = 0x800000;
        command(true, base);
        unsigned issued = 0, written = 0;
        bool active = false, pending = false;
        for (unsigned cycle = 0; cycle < 150000; ++cycle) {
            m.awready = !active && !pending && rng() % 3;
            m.wready = active && rng() % 3;
            m.bvalid = pending;
            m.bresp = fail && issued == bursts / 2 ? 2 : 0;
            m.clk = 0; m.eval();
            bool aw = m.awvalid && m.awready, w = m.wvalid && m.wready, b = m.bvalid && m.bready;
            check(!m.arvalid && !m.local_write_valid, "read traffic in write command");
            if (aw) check(m.awaddr == base + issued * 256 && m.awlen == 15 && m.awsize == 4 &&
                          m.awburst == 1, "write geometry");
            if (w) {
                check(bool(m.wlast) == (written % 16 == 15) && m.wstrb == 65535, "write strobe/last");
                for (unsigned l = 0; l < 4; ++l) check(m.wdata[l] == word(written, l), "write data");
            }
            tick();
            if (aw) { active = true; ++issued; }
            if (w && ++written % 16 == 0) { active = false; pending = true; }
            if (b) pending = false;
            if (m.done) {
                check(bool(m.error) == fail && !active && !pending && issued == bursts &&
                      written == bursts * 16, "write completion");
                return;
            }
        }
        throw std::runtime_error("write timeout");
    }
};
int main(int argc, char **argv) {
    try {
        check(argc == 2, "burst count required");
        Test t(std::stoul(argv[1]));
        t.read(0x100000, -1, false, 64, 8);
        t.read(0x800000, 0, false, 0, 1);
        t.read(0x400000, t.bursts / 2, true, 100, 2);
        t.read(0x200000, t.bursts - 1, false, 64, 4);
        t.write(true); t.write(false);
        t.read(0x100001, -1, false, 0, 8);
        t.read((1ULL << 40) - 256, -1, false, 0, 8);
        t.read((1ULL << 40) - t.bursts * 256ULL, -1, false, 0, 8);
        check(t.peak == 4, "four reads were not observed");
        std::cout << "STATE_DMA_PASS bursts=" << t.bursts << " cases=9 peak_outstanding=" << t.peak << "\n";
        return 0;
    } catch (const std::exception &e) { std::cerr << e.what() << "\n"; return 1; }
}
