// HDMI output of the A2000 486 bridgeboard, on a Raspberry Pi Pico 2.
//
// The dots of a VGA picture go from the wires into vga_fb by PIO and DMA; core 0 only reads the control bytes and starts
// that DMA afresh for each picture. Core 1 draws lines ahead of the beam into eight buffers, each with its HSTX
// commands in front, and two chained DMA channels feed them to the HSTX block, which makes the HDMI signals
// (as DVI: picture only). In VESA modes core 1 asks the FPGA for each line while it draws the one before.
// Everything runs from RAM at the standard 150 MHz, or at 200 MHz while the picture has 800 dots.
//
// The output is always 60 Hz: 640 x 480, 720 x 480 while the PC shows 720 dots, as in 80-column text, or 800 x 600.
// Pictures of fewer lines go in the middle.
//
// GP12+ 13- pair 2 (red), GP14+ 15- pair 1 (green), GP16+ 17- pair 0 (blue), GP18+ 19- clock;
// GP0-7 data, GP8 strobe for dots, GP9 strobe for control bytes, GP10 asks for a line. GP11, 20-22 and 26-28 are free.
#include "pico/stdlib.h"
#include "pico/multicore.h"
#include "hardware/clocks.h"
#include "hardware/dma.h"
#include "hardware/irq.h"
#include "hardware/pio.h"
#include "hardware/pll.h"
#include "hardware/resets.h"
#include "hardware/vreg.h"
#include "hardware/structs/bus_ctrl.h"
#include "hardware/structs/hstx_ctrl.h"
#include "hardware/structs/hstx_fifo.h"
#include "vga_core.h"
#include "hdmi.h"
#include "link.pio.h"

#define LINES 8
static uint32_t store[LINES + 1][HDMI_PREFIX + VGA_MAX_DOTS];           // the last one stays black
static uint32_t blank[2][HDMI_BLANK];                                  // lines without dots: [0] during vertical sync
static const uint32_t *volatile from[LINES]; static volatile uint32_t words[LINES];
static volatile uint32_t drawn, shown;            // lines ready, lines whose output has begun
volatile uint32_t late, slow;                     // for a debugger: lines not drawn in time, not received in time
static int cha, chb, chd;
static volatile bool asking;                      // core 1 has the DMA channel for the dots
#define PL pio1

static void __not_in_flash_func(line_done)(void) {  // one channel has ended and the other has started: aim the first at the line after
    int ch = dma_channel_get_irq1_status(cha) ? cha : chb; uint32_t n = shown + 2;
    dma_channel_acknowledge_irq1(ch);
    dma_channel_set_read_addr(ch, from[n % LINES], false); dma_channel_set_trans_count(ch, words[n % LINES], false);
    shown = n - 1;
}

static void output_stop(void) {
    irq_set_enabled(DMA_IRQ_1, false);
    hw_clear_bits(&dma_hw->ch[cha].al1_ctrl, DMA_CH0_CTRL_TRIG_EN_BITS); hw_clear_bits(&dma_hw->ch[chb].al1_ctrl, DMA_CH0_CTRL_TRIG_EN_BITS);
    dma_channel_abort(cha); dma_channel_abort(chb);
    dma_channel_acknowledge_irq1(cha); dma_channel_acknowledge_irq1(chb);
    hstx_ctrl_hw->csr = 0;
}

static void output_start(const hdmi_format *f, int fmt) {
    // HSTX sends two bits a clock and pair, ten a dot: 126 or 135 MHz, from the USB PLL, which nothing else here needs.
    // 800 x 600 takes 200 MHz, more than the 150 the RP2350 is sold for.
    if (f->mhz10 == 252) pll_init(pll_usb, 1, 1512 * MHZ, 6, 2); else if (f->mhz10 == 270) pll_init(pll_usb, 2, 1350 * MHZ, 5, 2); else pll_init(pll_usb, 1, 1200 * MHZ, 6, 1);
    vreg_set_voltage(f->mhz10 > 270 ? VREG_VOLTAGE_1_20 : VREG_VOLTAGE_1_10); busy_wait_us(200);
    set_sys_clock_khz(f->mhz10 > 270 ? 200000 : 150000, true);          // drawing 800 dots at 60 Hz needs it too
    clock_configure_undivided(clk_hstx, 0, CLOCKS_CLK_HSTX_CTRL_AUXSRC_VALUE_CLKSRC_PLL_USB, f->mhz10 * 500000);
    reset_block_num(RESET_HSTX); unreset_block_num_wait_blocking(RESET_HSTX);
    hdmi_colour c = hdmi_colours(fmt); int per = fmt ? 2 : 1;      // dots to a word
    hstx_ctrl_hw->expand_tmds = (c.bits[2] - 1) << HSTX_CTRL_EXPAND_TMDS_L2_NBITS_LSB | c.rot[2] << HSTX_CTRL_EXPAND_TMDS_L2_ROT_LSB |
        (c.bits[1] - 1) << HSTX_CTRL_EXPAND_TMDS_L1_NBITS_LSB | c.rot[1] << HSTX_CTRL_EXPAND_TMDS_L1_ROT_LSB |
        (c.bits[0] - 1) << HSTX_CTRL_EXPAND_TMDS_L0_NBITS_LSB | c.rot[0] << HSTX_CTRL_EXPAND_TMDS_L0_ROT_LSB;
    hstx_ctrl_hw->expand_shift = per << HSTX_CTRL_EXPAND_SHIFT_ENC_N_SHIFTS_LSB | (fmt ? 16u : 0u) << HSTX_CTRL_EXPAND_SHIFT_ENC_SHIFT_LSB | 1u << HSTX_CTRL_EXPAND_SHIFT_RAW_N_SHIFTS_LSB;
    for (int k = 0; k < 4; k++) {                 // k = 0-2: pair 2, 1, 0; 3: the clock
        uint32_t b = k == 3 ? HSTX_CTRL_BIT0_CLK_BITS : (uint32_t)(20 - 10 * k) << HSTX_CTRL_BIT0_SEL_P_LSB | (uint32_t)(21 - 10 * k) << HSTX_CTRL_BIT0_SEL_N_LSB;
        hstx_ctrl_hw->bit[2 * k] = b; hstx_ctrl_hw->bit[2 * k + 1] = b | HSTX_CTRL_BIT0_INV_BITS;
    }
    for (int i = 12; i < 20; i++) gpio_set_function(i, GPIO_FUNC_HSTX);
    for (int i = 0; i < 2; i++) {
        int ch = i ? chb : cha; dma_channel_config d = dma_channel_get_default_config(ch);
        channel_config_set_dreq(&d, DREQ_HSTX); channel_config_set_chain_to(&d, i ? cha : chb); channel_config_set_high_priority(&d, true);
        dma_channel_configure(ch, &d, &hstx_fifo_hw->fifo, from[i], words[i], false); dma_channel_set_irq1_enabled(ch, true);
    }
    irq_set_enabled(DMA_IRQ_1, true);
    dma_channel_start(cha);
    hstx_ctrl_hw->csr = HSTX_CTRL_CSR_EXPAND_EN_BITS | 5u << HSTX_CTRL_CSR_CLKDIV_LSB | 5u << HSTX_CTRL_CSR_N_SHIFTS_LSB | 2u << HSTX_CTRL_CSR_SHIFT_LSB | HSTX_CTRL_CSR_EN_BITS;
}

// ---- the link ----
static uint offd, offc;
static void __not_in_flash_func(dots_to)(void *at, int bytes) {      // the next bytes of picture go there
    dma_channel_abort(chd); pio_sm_set_enabled(PL, 0, false); pio_sm_clear_fifos(PL, 0); pio_sm_restart(PL, 0);
    pio_sm_exec(PL, 0, pio_encode_jmp(offd + (gpio_get(8) ? 2 : 0)));       // the strobe may rest at either level
    pio_sm_set_enabled(PL, 0, true);
    dma_channel_set_write_addr(chd, at, false); dma_channel_set_trans_count(chd, bytes / 4, true);
}
static uint32_t vline[2][VGA_LINE_BYTES / 4];
static void __not_in_flash_func(ask)(const vga_size *t, int n) {      // line n of a VESA picture, please; they come one after the other
    dots_to(vline[n & 1], t->bytes); gpio_xor_mask(1u << 10);
    if (n == 0) { busy_wait_at_least_cycles(8); gpio_xor_mask(1u << 10); }
}

static void __not_in_flash_func(core1_main)(void) {
    vga_size now, next; int y = 0; bool running = false; const hdmi_format *f = 0; int fmt = 0;
    irq_set_exclusive_handler(DMA_IRQ_1, line_done);
    vga_frame(&next);
    for (;;) {
        if (y == 0) {
            now = next; const hdmi_format *g = hdmi_for(now.w); asking = now.vesa;
            if (g != f || now.fmt != fmt) {                         // another format: the monitor will need a moment, as with any change of mode
                if (running) { while (drawn != shown + 1) tight_loop_contents(); output_stop(); }
                running = false; f = g; fmt = now.fmt; drawn = shown = 0;
                hdmi_blank(f, true, blank[0]); hdmi_blank(f, false, blank[1]); hdmi_prefix(f, store[LINES]);
            }
            if (now.vesa) ask(&now, 0);
        }
        while (running && drawn - shown >= LINES - 1) tight_loop_contents();
        uint32_t k = drawn % LINES, *o = store[k]; int p = y - (f->h - now.h) / 2;
        if (y >= f->h) { from[k] = blank[!hdmi_vsync(f, y)]; words[k] = HDMI_BLANK; }
        else {
            const uint8_t *src = 0; int n = p / now.rep;
            if (p < 0 || p >= now.h) o = store[LINES];
            else if (!now.vesa) src = vga_fb + n * now.bytes;
            else {
                src = (const uint8_t *)vline[n & 1];
                if (p % now.rep == 0) {           // it was asked for while the line before was drawn; now for the one after
                    for (int i = 0; dma_channel_is_busy(chd); i++) if (i > 1500) { slow++; break; }
                    if (p + now.rep < now.h) ask(&now, n + 1);
                }
            }
            if (src) { if (running && (int32_t)(drawn - shown) < 2) late++; else vga_line(&now, src, o + HDMI_PREFIX); }     // no time: what is in the buffer goes out again
            hdmi_prefix(f, o); from[k] = o; words[k] = HDMI_PREFIX + (fmt ? f->w / 2 : f->w);
        }
        drawn++; y++;
        if (y == f->h) vga_frame(&next);
        if (y == hdmi_lines(f)) y = 0;
        if (!running && drawn == LINES - 1) { output_start(f, fmt); running = true; }
    }
}

#define RING 1024
static uint8_t __attribute__((aligned(RING))) ring[RING];
static void sm(int n, uint off, pio_sm_config c, int bits) {
    sm_config_set_in_pins(&c, 0); sm_config_set_in_shift(&c, true, true, bits); sm_config_set_fifo_join(&c, PIO_FIFO_JOIN_RX);
    pio_sm_init(PL, n, off, &c); pio_sm_set_consecutive_pindirs(PL, n, 0, 10, false);
}

int main(void) {
    hw_set_bits(&bus_ctrl_hw->priority, BUSCTRL_BUS_PRIORITY_DMA_R_BITS | BUSCTRL_BUS_PRIORITY_DMA_W_BITS);
    vga_reset();
    for (int i = 0; i < 10; i++) { pio_gpio_init(PL, i); gpio_set_pulls(i, false, true); }
    gpio_init(10); gpio_set_dir(10, GPIO_OUT);
    offd = pio_add_program(PL, &link_dots_program); offc = pio_add_program(PL, &link_ctl_program);
    sm(0, offd, link_dots_program_get_default_config(offd), 32); sm(1, offc, link_ctl_program_get_default_config(offc), 8);
    cha = dma_claim_unused_channel(true); chb = dma_claim_unused_channel(true); chd = dma_claim_unused_channel(true); int chc = dma_claim_unused_channel(true);
    dma_channel_config d = dma_channel_get_default_config(chd);
    channel_config_set_read_increment(&d, false); channel_config_set_write_increment(&d, true); channel_config_set_dreq(&d, pio_get_dreq(PL, 0, false)); channel_config_set_high_priority(&d, true);
    dma_channel_configure(chd, &d, vga_fb, &PL->rxf[0], 0, false);
    d = dma_channel_get_default_config(chc);
    channel_config_set_transfer_data_size(&d, DMA_SIZE_8); channel_config_set_read_increment(&d, false); channel_config_set_write_increment(&d, true); channel_config_set_ring(&d, true, 10);
    channel_config_set_dreq(&d, pio_get_dreq(PL, 1, false));
    dma_channel_configure(chc, &d, ring, (uint8_t *)&PL->rxf[1] + 3, dma_encode_endless_transfer_count(), true);       // the byte is at the top of the word
    pio_sm_exec(PL, 1, pio_encode_jmp(offc + (gpio_get(9) ? 2 : 0))); pio_sm_set_enabled(PL, 1, true);
    multicore_launch_core1(core1_main);
    for (uint32_t rp = 0;;) {
        uint32_t wp = (dma_channel_hw_addr(chc)->write_addr - (uint32_t)ring) % RING;
        for (; rp != wp; rp = (rp + 1) % RING)
            if (vga_ctl(ring[rp]) && !vga_next.vesa && !vga_next.dark && !asking) dots_to(vga_fb, vga_next.bytes * vga_next.h);      // a picture is about to begin
    }
}
