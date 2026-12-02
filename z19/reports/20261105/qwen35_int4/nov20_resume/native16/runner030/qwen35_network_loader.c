/* Z19 A53 inference firmware for the JTAG mailbox. */
#include <stdint.h>
#include <string.h>
#include "xparameters.h"
#include "xparameters_ps.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xil_mmu.h"
#include "xuartps_hw.h"
#include "xtime_l.h"
#define Z19_CTRL_BASE 0x500000000ULL
#define Z19_PS_BASE 0x800000000ULL
#define Z19_MAX_TOKENS 1024U

#define MAX_CHUNK (1U << 20)
#define CSR Z19_CTRL_BASE
static unsigned runner_active;
#define LOG_META ((volatile uint32_t *)0xffff0ff0ULL)
#define LOG_DATA ((volatile char *)0xffff1000ULL)
#define LOG_SIZE 12288U

/* Retain the UART transcript in OCM, also readable through the existing JTAG
 * connection when the host's USB serial permissions change after reconnect. */
void outbyte(char c) {
    unsigned cursor = LOG_META[1];
    if (cursor < LOG_SIZE) {
        LOG_DATA[cursor] = c;
        __asm__ volatile("dsb sy" ::: "memory");
        LOG_META[1] = cursor + 1;
    }
    XUartPs_SendByte(XPAR_PSU_UART_0_BASEADDR, (unsigned char)c);
}

/* The BSP supplies startup; GNU newlib calls these C-only init/fini hooks. */
void _init(void) {}
void _fini(void) {}

static int model_range(uint64_t address, uint32_t bytes) {
    uint64_t end = address + bytes;
    if (!bytes || bytes > MAX_CHUNK || end < address) return 0;
    const uint64_t span = 0x10000000ULL;
    return (address >= Z19_PS_BASE && end <= Z19_PS_BASE + span) ||
           (address >= 0x880000000ULL && end <= 0x880000000ULL + span);
}
static uint32_t crc32_memory(uint64_t address, uint32_t bytes) {
    const uint8_t *p = (const void *)(uintptr_t)address;
    uint32_t crc = 0xffffffff;
    /* Device model RAM requires naturally aligned bulk loads. */
    while (bytes && ((uintptr_t)p & 7)) {
        unsigned byte = *(const volatile uint8_t *)p++;
        __asm__ volatile("crc32b %w0, %w0, %w1" : "+r"(crc) : "r"(byte));
        bytes--;
    }
    while (bytes >= 8) {
        uint64_t word = *(const volatile uint64_t *)p;
        __asm__ volatile("crc32x %w0, %w0, %1" : "+r"(crc) : "r"(word));
        p += 8; bytes -= 8;
    }
    while (bytes--) {
        unsigned byte = *(const volatile uint8_t *)p++;
        __asm__ volatile("crc32b %w0, %w0, %w1" : "+r"(crc) : "r"(byte));
    }
    return crc ^ 0xffffffff;
}
static int csr_readable(uint64_t address) {
    if (address & 3) return 0;
    if (address == CSR || address == CSR+4 || address == CSR+8 ||
        address == CSR+12 || address == CSR+16) return 1;
    if (address >= CSR+0x100 && address < CSR+0x200) return 1;
    if (address >= CSR+0x1000 && address < CSR+0x2000)
        return (Xil_In32(CSR) & 7) == 2;
    return 0;
}
static int csr_writable(uint64_t address, uint32_t value) {
    if (runner_active || (address & 3) || (Xil_In32(CSR) & 1)) return 0;
    if (address == CSR) return value == 1 && (Xil_In32(CSR) & 8);
    return address == CSR+0x10 ||
        (address >= CSR+0x20 && address <= CSR+0x2c) ||
        (address >= CSR+0x100 && address < CSR+0x200);
}

#include "qwen35_board_runner.h"

struct mailbox_result {
    uint32_t value;
    uint64_t count;
};

static int execute_command(uint64_t op, uint64_t address, uint64_t length,
                           struct mailbox_result *result) {
    if (length > UINT32_MAX) return -1;
    switch (op) {
    case 0:
        result->value = Xil_In32(CSR + 4);
        result->count = Z19_MAX_TOKENS;
        break;
    case 3:
        if (!csr_readable(address)) return -1;
        result->value = Xil_In32(address);
        result->count = 4;
        break;
    case 4:
        if (!csr_writable(address, length)) return -1;
        Xil_Out32(address, (uint32_t)length);
        __asm__ volatile("dsb sy" ::: "memory");
        result->value = 0;
        result->count = 4;
        break;
    case 8:
    case 9: {
        const void *payload = (const void *)0xfffe0000ULL;
        if (runner_active || address || !length || length > 65536 || (Xil_In32(CSR) & 1))
            return -1;
        int status = op == 8 ? runner_load_plan(payload, length) : runner_start(payload, length);
        if (status) return -1;
        result->value = crc32_memory((uintptr_t)payload, length);
        result->count = length;
        break;
    }
    case 10:
        if (address == 0) {
            result->value = runner_active | (runner_done << 1) |
                            ((runner_error != 0) << 2) | (runner_error << 8);
            result->count = runner_generated;
        } else if (address == 1 && length < runner_generated) {
            result->value = runner_tokens[length];
            result->count = runner_logits[length];
        } else if (address == 2 && length < runner_generated) {
            result->value = length;
            result->count = runner_times[length];
        } else if (address == 3) {
            XTime now;
            XTime_GetTime(&now);
            result->value = runner_input_count;
            result->count = (runner_done ? runner_finished : now) - runner_started;
#ifdef QWEN_PROFILE_RUNNER
        } else if (address >= 4 && address <= 6) {
            result->value = 0;
            if (address == 4) result->count = runner_config_ticks;
            else if (address == 5) result->count = runner_compute_ticks;
            else result->count = runner_readback_ticks;
#endif
        } else {
            return -1;
        }
        break;
    case 11:
        if (address || length) return -1;
        result->value = 0x51335201U;
        result->count = COUNTS_PER_SECOND;
        break;
    default:
        return -1;
    }
    return 0;
}

/* JTAG writes the payload at 0xfffe0000, then publishes the request sequence.
 * Publish the reply sequence only after writing status, value and count. */
__attribute__((noreturn)) static void jtag_mailbox_loop(void) {
    volatile uint64_t *m = (void *)0xffff8000ULL;
    uint64_t last = 0;
    for (unsigned i = 0; i < 9; i++) m[i] = 0;
    m[0] = 0x514a544147303031ULL;
    __asm__ volatile("dsb sy" ::: "memory");
    for (;;) {
        uint64_t seq = m[1];
        if (seq != last) {
            __asm__ volatile("dmb sy" ::: "memory");
            struct mailbox_result result;
            int bad = execute_command(m[6], m[7], m[8], &result);
            m[3] = bad ? 1 : 0;
            m[4] = bad ? 0 : result.value;
            m[5] = bad ? 0 : result.count;
            last = seq;
            __asm__ volatile("dsb sy" ::: "memory");
            m[2] = seq;
        }
        runner_step();
    }
}

int main(void) {
    /* Large buffers are outside the OCM .bss zero range. Initialize while PL idle. */
    /* Dedicated OCM mailbox is staged by JTAG for each command. */
    Xil_SetTlbAttributes(0xfffc0000, NORM_NONCACHE);
    LOG_META[0] = 0x5a19a001;
    LOG_META[1] = 0;
    xil_printf("\r\nQwen3.5 board runner starting\r\n");
    /* Serialize CPU model accesses as in the successful OCM single-reader test.
     * Code, control, tables and stack are OCM; large software buffers stay cached. */
    for (uintptr_t offset=0;offset<0x10000000;offset+=0x200000) {
        Xil_SetTlbAttributes(0x20000000+offset, STRONG_ORDERED);
        Xil_SetTlbAttributes(0x40000000+offset, STRONG_ORDERED);
    }
    Xil_SetTlbAttributes(CSR, DEVICE_MEMORY);
    jtag_mailbox_loop();
}
