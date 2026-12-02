/* Exercise the qualified runner with emulated MMIO. The plan and request are
 * produced by the same Python entry points used on the board. */
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CSR 0x500000000ULL
#define Z19_PS_BASE 0x800000000ULL
#define MAX_CHUNK (1U << 20)
#define Z19_MAX_TOKENS 16384U
#define COUNTS_PER_SECOND 33333332ULL
typedef uint64_t XTime;
#ifndef TEST_IMAGE_ID
#define TEST_IMAGE_ID 0x51333563U
#endif
static unsigned image = TEST_IMAGE_ID, runner_active, mode, stream_index, rope_count;
static uint64_t ticks;
static unsigned expected_position;
static void XTime_GetTime(XTime *out) { *out = ++ticks; }
static unsigned Xil_In32(uint64_t address) {
    if (address == CSR) return 10;
    if (address == CSR+4) return image;
    if (address == CSR+8) return 19;
    return 0;
}
static void Xil_Out32(uint64_t address, unsigned value) {
    if (address == CSR+0x100) mode = value;
    if (address == CSR+0x10) stream_index = value;
    if (address == CSR+0x28) {
        unsigned kind = (stream_index >> 16) & 7;
        if (kind == 6 || kind == 7) {
            unsigned i = stream_index & 63;
            double frequency = pow(10000000.0, -(int)(i % 32) / 32.0);
            double angle = expected_position * frequency;
            float actual;
            memcpy(&actual, &value, sizeof actual);
            /* The A53 computes phase with single-precision multiplication. */
            assert(fabs(actual - (kind == 7 ? sin(angle) : cos(angle))) < 0.002);
            rope_count++;
        }
    }
}
#include "model_range.h"
#include "qwen35_board_runner.h"

static unsigned read_file(const char *path, uint8_t *data, size_t size) {
    FILE *file = fopen(path, "rb");
    assert(file);
    size_t n = fread(data, 1, size, file);
    assert(feof(file) && !ferror(file));
    fclose(file);
    return (unsigned)n;
}

int main(int argc, char **argv) {
    assert(argc == 3);
    uint8_t plan[8192], request[65536];
    unsigned bytes = read_file(argv[1], plan, sizeof plan);
    for (unsigned i = 0; i < bytes; i++) assert(runner_load_plan(plan,i) < 0);
    image = 0x51333533;
    assert(runner_load_plan(plan,bytes) < 0);
    image = TEST_IMAGE_ID == 0x51333566U ? 0x51333565U : 0x51333566U;
    assert(runner_load_plan(plan,bytes) < 0);
    image = TEST_IMAGE_ID;
    plan[0] ^= 1;  /* Distinguish block80 and compact 16K plans. */
    assert(runner_load_plan(plan,bytes) < 0);
    plan[0] ^= 1;
    assert(runner_load_plan(plan,bytes) == 0);
    /* First layer slot 5 begins after the header, norms and five base pairs. */
    unsigned offset = 100 + 20 + 5 * 16;
    plan[offset+3] ^= 1;
    assert(runner_load_plan(plan,bytes) < 0);
    plan[offset+3] ^= 1;
    assert(runner_load_plan(plan,bytes) == 0);
    assert(model_range(0x81ffffffcULL,4) && !model_range(0x81ffffffcULL,8));
    assert(model_range(0x89ffffffcULL,4) && !model_range(0x89ffffffcULL,8));

    unsigned request_size = read_file(argv[2], request, sizeof request);
    assert(request_size == 49164);
    uint32_t bad[] = {16384, 2, 1};
    assert(runner_start(bad,sizeof bad) < 0);
    uint32_t large = 0xffffffffU;
    memcpy(request+4, &large, 4);
    assert(runner_start(request,request_size) < 0);
    uint32_t one = 1;
    memcpy(request+4, &one, 4);
    request[request_size-1] ^= 0xf0;
    assert(runner_start(request,request_size) < 0);
    request[request_size-1] ^= 0xf0;
    assert(!runner_active && runner_start(request,request_size-1) < 0);
    assert(runner_start(request,request_size) == 0 && runner_active);
    assert(runner_input[0] == 0 && runner_input[1] == 248044);
    for (unsigned i=2; i<16384; i++) assert(runner_input[i] == ((i-2)*367)%248320);
    assert(runner_start(request,request_size) < 0);

    const unsigned positions[] = {0, 1023, 1024, 8192, 16383};
    for (unsigned j=0; j<sizeof positions/sizeof positions[0]; j++) {
        expected_position = positions[j];
        runner_phase=1; runner_position=expected_position; runner_layer_index=3; rope_count=0;
        runner_step();
        assert(runner_phase==2 && !runner_error && (mode>>8)==expected_position);
        assert(rope_count==256);
    }
    runner_phase=2; runner_layer_index=23; runner_position=1023;
    runner_step();
    assert(runner_position==1024 && runner_phase==0);
    runner_position=16383; runner_phase=2; runner_layer_index=23;
    runner_step();
    assert(runner_phase==3 && runner_position==16383);
    runner_step(); runner_step();
    assert(runner_done && !runner_active && runner_generated==1 && runner_tokens[0]==19);

    uint8_t short_request[16]={1,0,0,0,0,64,0,0,1,0,0,0,19,0,0,0};
    short_request[15]=1;
    assert(runner_start(short_request,sizeof short_request)<0);
    short_request[15]=0;
    assert(runner_start(short_request,sizeof short_request)==0);
    ticks += (1ULL << 36);
    for (unsigned i=0; i<Z19_MAX_TOKENS; i++) {
        assert(runner_active && runner_position==i);
        runner_engine_started=ticks;
        runner_phase=4;
        runner_step();
        assert(runner_tokens[i]==19 && runner_times[i]>(1ULL<<32));
    }
    assert(runner_generated==16384 && runner_done && !runner_active && !runner_error);
    puts("NATIVE16K_RUNNER_ABI_PASS plan=7300 prompt_ids=16384 mailbox_bytes=49164 generated_slots=16384 rejected_overrun=1 invalid_state_rejected=1");
    return 0;
}
