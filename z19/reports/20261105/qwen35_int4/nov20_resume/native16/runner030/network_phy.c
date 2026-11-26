/* Z19 GEM3 / KSZ9031 PHY support. These symbols replace the adapter's
 * Marvell-default PHY implementation at application link time.
 * Register reference: Microchip KSZ9031RNX DS00002117K, sections 3.9, 4.2.
 * The actual board responds at address 1; discover it rather than assuming
 * the address 3 documented in Z19_UG.pdf.
 */
#include "xemacps.h"
#include "lwip/arch.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "sleep.h"

u32_t phymapemac0[32], phymapemac1[32];
unsigned z19_phy_link_speed;

void detect_phy(XEmacPs *mac) {
    unsigned found = 0;
    for (unsigned p = 0; p < 32; ++p) {
        u16 id1 = 0, id2 = 0;
        XEmacPs_PhyRead(mac, p, 2, &id1);
        XEmacPs_PhyRead(mac, p, 3, &id2);
        if (id1 == 0x22 && (id2 & 0xfff0) == 0x1620) {
            phymapemac0[p] = 1;
            ++found;
            xil_printf("KSZ9031 address=%d id=%04x:%04x\r\n", p, id1, id2);
        }
    }
    if (found != 1) {
        xil_printf("PHY discovery failed: count=%d\r\n", found);
        for (;;) {}
    }
}

static u16 mmd_read(XEmacPs *mac, unsigned phy, unsigned reg) {
    u16 value;
    XEmacPs_PhyWrite(mac, phy, 13, 2);
    XEmacPs_PhyWrite(mac, phy, 14, reg);
    XEmacPs_PhyWrite(mac, phy, 13, 0x4002);
    XEmacPs_PhyRead(mac, phy, 14, &value);
    return value;
}

static void mmd_write(XEmacPs *mac, unsigned phy, unsigned device, unsigned reg, u16 value) {
    XEmacPs_PhyWrite(mac, phy, 13, device);
    XEmacPs_PhyWrite(mac, phy, 14, reg);
    XEmacPs_PhyWrite(mac, phy, 13, 0x4000 | device);
    XEmacPs_PhyWrite(mac, phy, 14, value);
}

u32_t phy_setup_emacps(XEmacPs *mac, u32_t phy) {
    u16 status = 0, control, special;
    xil_printf("PHY skew ctrl=%04x rx=%04x tx=%04x clk=%04x\r\n",
               mmd_read(mac, phy, 4), mmd_read(mac, phy, 5),
               mmd_read(mac, phy, 6), mmd_read(mac, phy, 8));
    XEmacPs_PhyRead(mac, phy, 0, &control);
    /* Preserve pad skews; use the 16 ms FLP timing recommended by the
     * KSZ9031RNX data sheet, Figure 7-3, for all link partners. */
    mmd_write(mac, phy, 0, 4, 0x0006);
    mmd_write(mac, phy, 0, 3, 0x1a80);
    XEmacPs_PhyWrite(mac, phy, 0, (control & ~0x0c00) | 0x1200);
    for (unsigned i = 0;; ++i) {
        XEmacPs_PhyRead(mac, phy, 1, &status);
        XEmacPs_PhyRead(mac, phy, 1, &status);
        if ((status & 0x24) == 0x24) break;
        if (i == 0) xil_printf("Z19_WAIT_FOR_PS_J8_LINK status=%04x\r\n", status);
        usleep(100000);
    }
    XEmacPs_PhyRead(mac, phy, 31, &special);
    if (!(special & 8)) {
        xil_printf("PHY full duplex required: %04x\r\n", special);
        return XST_FAILURE;
    }
    unsigned speed = (special & 64) ? 1000 : (special & 32) ? 100 : 10;
    unsigned div0 = speed == 1000 ? 12 : 60;
    unsigned div1 = speed == 10 ? 10 : 1;
    u32 clock = Xil_In32(0xff5e005c);
    Xil_Out32(0xff5e005c, (clock & ~0x003f3f00U) | div0 << 8 | div1 << 16);
    z19_phy_link_speed = speed;
    xil_printf("Z19_PHY_LINK speed=%d full_duplex=1 status=%04x\r\n", speed, special);
    return speed;
}
