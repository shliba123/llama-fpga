#include <stdint.h>
#include <string.h>
#define CSR 0x500000000ULL
#define Z19_PS_BASE 0x800000000ULL
#define MAX_CHUNK 1048576
#define COUNTS_PER_SECOND 200000000ULL
#define Z19_MAX_TOKENS 16384U
typedef uint64_t XTime;
extern unsigned Xil_In32(uint64_t);
extern void Xil_Out32(uint64_t, unsigned);
extern void XTime_GetTime(XTime *);
static unsigned runner_active;
#include "model_range.h"
extern void profile_copy(void *, uint64_t, unsigned);
extern void token_complete(unsigned, unsigned, unsigned);
#include "profile_runner.h"

int measure_position(const void *plan, unsigned bytes, unsigned pos, unsigned real_run) {
    static uint32_t request[3 + (Z19_MAX_TOKENS * 3 + 3) / 4];
    if (pos >= Z19_MAX_TOKENS) return -1;
    request[0] = pos + 1;
    request[1] = real_run ? 2 : 1;
    request[2] = 1;
    if (real_run) {
        if (pos != 0) return -1;
        request[3] = 248045;  // One packed, little-endian 24-bit input ID plus padding.
    }
    if (runner_load_plan(plan, bytes) ||
        runner_start(request, 12 + ((3 * (pos + 1) + 3) & ~3U))) return -1;
    // The synthetic timing fixture may begin at a chosen position with empty state.
    // Real-weight decoding starts at zero and carries the previous token and state.
    runner_position = pos;
    while (runner_active) {
        unsigned before = runner_generated;
        runner_step();
        if (runner_generated != before)
            token_complete(runner_position, runner_tokens[before], runner_logits[before]);
        if (runner_error) return -(int)runner_error - 1;
    }
    return runner_done && runner_generated == request[1] && runner_tokens[0] < 248320 ? 0 : -1;
}
