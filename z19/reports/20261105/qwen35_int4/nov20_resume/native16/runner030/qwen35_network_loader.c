/* RAM-only Z19 model loader. Private direct Ethernet link, TCP port 19019.
 * All protocol integers are little endian. One request at a time.
 * Request:  magic, operation, sequence, length (u32), address (u64).
 * Response: magic, status, sequence, value (u32), count (u64).
 * Ops: 0 identity, 1 write+DDR CRC32, 2 DDR CRC32, 3 CSR read,
 *      4 CSR write (length=value), 5 zero+DDR CRC32,
 *      6 atomic-validation config batch (offset,value pairs), 7 capabilities.
 * Writes are restricted to the model map. No arbitrary register access.
 */
#include <stdint.h>
#include <string.h>
#include "xparameters.h"
#include "xparameters_ps.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xil_cache.h"
#include "xil_mmu.h"
#include "xscugic.h"
#include "xuartps_hw.h"
#include "xtime_l.h"
#include "lwip/init.h"
#include "lwip/tcp.h"
#include "lwip/priv/tcp_priv.h"
#include "netif/xadapter.h"
#if defined(Z19_NETWORK_POLLING)
#include "netif/xemacpsif.h"
#endif
#define Z19_CTRL_BASE 0x500000000ULL
#define Z19_PS_BASE 0x800000000ULL
#define Z19_MAX_TOKENS 1024U

#define MAGIC_REQUEST 0x5a194e51U
#define MAGIC_RESPONSE 0x5a194e52U
#define MAX_CHUNK (1U << 20)
#define CSR Z19_CTRL_BASE
struct request { uint32_t magic, op, seq, length; uint64_t address; };
struct response { uint32_t magic, status, seq, value; uint64_t count; };
_Static_assert(sizeof(struct request) == 24, "Protocol request size");
_Static_assert(sizeof(struct response) == 24, "Protocol response size");
static struct netif iface;
static struct tcp_pcb *client;
static struct request request;
static struct response response;
static unsigned header_bytes, data_bytes;
static int pending;
static unsigned runner_active;
static uint32_t config_batch[MAX_CHUNK / sizeof(uint32_t)];
extern unsigned z19_phy_link_speed;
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
static void zero_model_memory(uint64_t address,uint32_t bytes) {
    volatile uint8_t *p=(volatile void *)(uintptr_t)address;
    while(bytes && ((uintptr_t)p&7)){*p++=0;bytes--;}
    while(bytes>=8){*(volatile uint64_t *)p=0;p+=8;bytes-=8;}
    while(bytes--)*p++=0;
    __asm__ volatile("dsb sy" ::: "memory");
}
static void send_response(void) {
    if (pending && client && tcp_sndbuf(client) >= sizeof response &&
        tcp_write(client, &response, sizeof response, TCP_WRITE_FLAG_COPY) == ERR_OK) {
        pending = 0;
        tcp_output(client);
    }
}
static void complete_request(unsigned status, unsigned value, uint64_t count) {
    response = (struct response){MAGIC_RESPONSE, status, request.seq, value, count};
    pending = 1;
    header_bytes = data_bytes = 0;
    send_response();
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

/* Batch configuration cannot start compute. Validate every entry before any
 * side effects; an interrupted upload leaves accelerator configuration intact. */
static int execute_config_batch(void) {
    if (Xil_In32(CSR) & 1) return -1;
    for (unsigned i = 0; i < request.length / 4; i += 2) {
        uint32_t offset = config_batch[i];
        if (!offset || offset >= 0x200 ||
            !csr_writable(CSR + offset, config_batch[i + 1])) return -1;
    }
    for (unsigned i = 0; i < request.length / 4; i += 2)
        Xil_Out32(CSR + config_batch[i], config_batch[i + 1]);
    __asm__ volatile("dsb sy" ::: "memory");
    complete_request(0, crc32_memory((uintptr_t)config_batch, request.length), request.length);
    return 0;
}

static int execute_header(void) {
    if (request.magic != MAGIC_REQUEST || pending) return -1;
    switch (request.op) {
    case 0:
        complete_request(0, Xil_In32(CSR + 4), Z19_MAX_TOKENS);
        break;
    case 11:
        if(request.address || request.length)return -1;
        complete_request(0,0x51335201U,COUNTS_PER_SECOND);
        break;
    case 10:
        if(request.address==0)complete_request(0,runner_active|(runner_done<<1)|((runner_error!=0)<<2)|(runner_error<<8),runner_generated);
        else if(request.address==1 && request.length<runner_generated)complete_request(0,runner_tokens[request.length],runner_logits[request.length]);
        else if(request.address==2 && request.length<runner_generated)complete_request(0,request.length,runner_times[request.length]);
        else if(request.address==3){XTime now;XTime_GetTime(&now);complete_request(0,runner_input_count,(runner_done?runner_finished:now)-runner_started);}
#ifdef QWEN_PROFILE_RUNNER
        else if(request.address==4)complete_request(0,0,runner_config_ticks);
        else if(request.address==5)complete_request(0,0,runner_compute_ticks);
        else if(request.address==6)complete_request(0,0,runner_readback_ticks);
#endif
        else return -1;
        break;
    case 8:
    case 9:
        if(runner_active || request.address || !request.length || request.length>65536 || (Xil_In32(CSR)&1))return -1;
        return 0;
    case 7:
        if (request.address || request.length) return -1;
        complete_request(0, 0x51334201U, MAX_CHUNK);
        break;
    case 6:
        if (runner_active || request.address || !request.length || request.length > MAX_CHUNK ||
            (request.length & 7) || (Xil_In32(CSR) & 1)) return -1;
        return 0;
    case 1:
    case 2:
    case 5:
        if (runner_active || !model_range(request.address, request.length) || (Xil_In32(CSR) & 1)) return -1;
        if (request.op == 1 || request.op == 5) runner_cache_ready=0;
        if (request.op == 1) return 0;
        if (request.op == 5) zero_model_memory(request.address, request.length);
        __asm__ volatile("dsb sy" ::: "memory");
        complete_request(0, crc32_memory(request.address, request.length), request.length);
        break;
    case 3:
        if (!csr_readable(request.address)) return -1;
        complete_request(0, Xil_In32(request.address), 4);
        break;
    case 4:
        if (!csr_writable(request.address, request.length)) return -1;
        Xil_Out32(request.address, request.length);
        __asm__ volatile("dsb sy" ::: "memory");
        complete_request(0, 0, 4);
        break;
    default: return -1;
    }
    return 0;
}
static void connection_error(void *arg, err_t error) {
    (void)arg; (void)error;
    client = NULL; pending = 0; header_bytes = data_bytes = 0;
}
static err_t receive(void *arg, struct tcp_pcb *pcb, struct pbuf *packet, err_t error) {
    (void)arg;
    if (!packet) {
        client = NULL;
        tcp_arg(pcb, NULL); tcp_recv(pcb, NULL); tcp_err(pcb, NULL);
        if (tcp_close(pcb) != ERR_OK) {tcp_abort(pcb); return ERR_ABRT;}
        return ERR_OK;
    }
    if (error != ERR_OK) {pbuf_free(packet); return error;}
    for (struct pbuf *part = packet; part; part = part->next) {
        const uint8_t *source = part->payload;
        unsigned left = part->len;
        while (left) {
            if (header_bytes < sizeof request) {
                unsigned n = sizeof request - header_bytes;
                if (n > left) n = left;
                memcpy((uint8_t *)&request + header_bytes, source, n);
                header_bytes += n; source += n; left -= n;
                if (header_bytes == sizeof request && execute_header()) goto invalid;
            } else {
                unsigned n = request.length - data_bytes;
                if (n > left) n = left;
                void *destination = (request.op == 6 || request.op == 8 || request.op == 9) ?
                    (void *)((uint8_t *)config_batch + data_bytes) :
                    (void *)(uintptr_t)(request.address + data_bytes);
                memcpy(destination, source, n);
                data_bytes += n; source += n; left -= n;
                if (data_bytes == request.length) {
                    __asm__ volatile("dsb sy" ::: "memory");
                    if (request.op == 6) {
                        if (execute_config_batch()) goto invalid;
                    } else if(request.op==8 || request.op==9) {
                        int status=request.op==8 ? runner_load_plan(config_batch,request.length) : runner_start(config_batch,request.length);
                        if(status)goto invalid;
                        complete_request(0,crc32_memory((uintptr_t)config_batch,request.length),request.length);
                    } else {
                        complete_request(0, crc32_memory(request.address, request.length), request.length);
                    }
                }
            }
        }
    }
    tcp_recved(pcb, packet->tot_len);
    pbuf_free(packet);
    return ERR_OK;
invalid:
    pbuf_free(packet);
    tcp_abort(pcb);
    return ERR_ABRT;
}
static err_t accept_client(void *arg, struct tcp_pcb *pcb, err_t error) {
    (void)arg;
    if (error != ERR_OK) return error;
    if (client) {tcp_abort(pcb); return ERR_ABRT;}
    client = pcb; header_bytes = data_bytes = 0; pending = 0;
    tcp_nagle_disable(pcb);
    tcp_recv(pcb, receive);
    tcp_err(pcb, connection_error);
    return ERR_OK;
}

/* Isolated diagnostic transport, no GEM initialization. Host writes payload
 * at OCM fffe0000 (max64KiB), then op/address/length and seq in mailbox.
 * Words: identity, submitted seq, completed seq, status, value, count,
 * op, address, length. Sequence is submitted LAST; response ack written LAST. */
__attribute__((noreturn)) static void jtag_mailbox_loop(void) {
    volatile uint64_t *m=(void*)0xffff8000ULL;
    uint64_t last=0;
    for(unsigned i=0;i<9;i++)m[i]=0;
    m[0]=0x514a544147303031ULL;
    __asm__ volatile("dsb sy" ::: "memory");
    for(;;) {
        uint64_t seq=m[1];
        if(seq!=last) {
            __asm__ volatile("dmb sy" ::: "memory");
            uint64_t op=m[6], address=m[7], length=m[8];
            int bad=(op!=0 && op!=3 && op!=4 && op!=8 && op!=9 && op!=10 && op!=11) || length>0xffffffffULL;
            pending=0;
            request=(struct request){MAGIC_REQUEST,(uint32_t)op,(uint32_t)seq,(uint32_t)length,address};
            if(!bad)bad=execute_header();
            if(!bad && op==1)complete_request(0,crc32_memory(address,(unsigned)length),length);
            if(!bad && (op==8 || op==9)) {
                const void *payload=(const void *)0xfffe0000ULL;
                bad=op==8?runner_load_plan(payload,(unsigned)length):runner_start(payload,(unsigned)length);
                if(!bad)complete_request(0,crc32_memory((uintptr_t)payload,(unsigned)length),length);
            }
            m[3]=bad?1:response.status;
            m[4]=bad?0:response.value;m[5]=bad?0:response.count;
            pending=0;last=seq;
            __asm__ volatile("dsb sy" ::: "memory");m[2]=seq;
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
    if (Xil_In32(CSR + 4) != 0x51333501U && Xil_In32(CSR + 4) != 0x51333502U && Xil_In32(CSR + 4) != 0x51333503U && Xil_In32(CSR + 4) != 0x51333513U) {
        xil_printf("Wrong accelerator image\r\n"); return 1;
    }
    xil_printf("Z19 DDR mapping and CSR identity PASS\r\n");
    Xil_ExceptionInit();
    XScuGic_DeviceInitialize(XPAR_SCUGIC_0_DEVICE_ID);
    /* This ELF runs at secure EL3 after a processor-only JTAG reset. The
     * previous boot can leave GEM3 in non-secure Group 1, whereas the BSP
     * enables only Group 0 in GICD_CTLR. Explicitly assign our GEM interrupt
     * to Group 0 so received frames reach the registered IRQ handler. */
    const unsigned gem_irq = XPAR_XEMACPS_3_INTR;
    const uintptr_t group = XPAR_SCUGIC_0_DIST_BASEADDR + 0x80 + (gem_irq / 32) * 4;
    Xil_Out32(group, Xil_In32(group) & ~(1U << (gem_irq % 32)));
    Xil_ExceptionRegisterHandler(XIL_EXCEPTION_ID_IRQ_INT,
        (Xil_ExceptionHandler)XScuGic_DeviceInterruptHandler,
        (void *)(uintptr_t)XPAR_SCUGIC_0_DEVICE_ID);
    lwip_init();
    ip_addr_t ip, mask, gateway;
    IP4_ADDR(&ip, 172, 31, 209, 19);
    IP4_ADDR(&mask, 255, 255, 255, 0);
    IP4_ADDR(&gateway, 0, 0, 0, 0);
    unsigned char mac[] = {0x02, 0x5a, 0x19, 0x00, 0x00, 0x01};
    if (!xemac_add(&iface, &ip, &mask, &gateway, mac, XPAR_XEMACPS_0_BASEADDR)) {
        xil_printf("GEM3 initialization failed\r\n"); return 2;
    }
    if (!z19_phy_link_speed) {
        xil_printf("PHY initialization failed\r\n"); return 5;
    }
    netif_set_default(&iface);
#if defined(Z19_NETWORK_POLLING)
    /* A processor-only restart can inherit unusable interrupt routing from
     * the previous boot. This standalone transport needs no IRQ-driven work;
     * service the same GEM driver's RX/TX callbacks from the main loop. Keep
     * IRQs masked so the polling and exception paths cannot race each other. */
    Xil_ExceptionDisableMask(XIL_EXCEPTION_IRQ);
    Xil_Out32(XPAR_SCUGIC_0_DIST_BASEADDR + 0x180 + (gem_irq / 32) * 4,
              1U << (gem_irq % 32));
    struct xemac_s *adapter = iface.state;
    if (!adapter || !adapter->state) return 6;
    xemacpsif_s *gem = adapter->state;
    xil_printf("Z19_GEM3_SERVICE_MODE polling\r\n");
#else
    Xil_ExceptionEnableMask(XIL_EXCEPTION_IRQ);
#endif
    netif_set_up(&iface);
    struct tcp_pcb *listener = tcp_new_ip_type(IPADDR_TYPE_V4);
    if (!listener || tcp_bind(listener, IP_ADDR_ANY, 19019) != ERR_OK) return 3;
    listener = tcp_listen(listener);
    if (!listener) return 4;
    tcp_accept(listener, accept_client);
    xil_printf("Z19_NETWORK_READY ip=172.31.209.19 port=19019\r\n");
    XTime last, now;
    XTime_GetTime(&last);
    unsigned odd = 0;
    for (;;) {
#if defined(Z19_NETWORK_POLLING)
        XEmacPs_IntrHandler(&gem->emacps);
#endif
        xemacif_input(&iface);
        send_response();
        runner_step();
        XTime_GetTime(&now);
        if (now - last >= COUNTS_PER_SECOND / 4) {
            last = now;
            tcp_fasttmr();
            if (++odd & 1) tcp_slowtmr();
        }
    }
}
