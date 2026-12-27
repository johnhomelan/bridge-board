// HDMI output of the A2000 486 bridgeboard, on a Raspberry Pi Pico 2.
//
// Core 0 takes 32-bit words from the card (link.pio, by DMA into a ring) and keeps the copy of video memory
// and registers up to date. Core 1 draws lines ahead of the beam into eight buffers, each with its HSTX
// commands in front, and two chained DMA channels feed them to the HSTX block, which makes the HDMI signals
// (as DVI: picture only). Everything runs from RAM at the standard 150 MHz.
//
// The output is always 60 Hz: 640 x 480, or 720 x 480 while the PC shows 720 dots, as in 80-column text.
// Pictures of fewer lines go in the middle.
//
// GP12+ 13- pair 2 (red), GP14+ 15- pair 1 (green), GP16+ 17- pair 0 (blue), GP18+ 19- clock; GP20 link clock, GP21-22 data.
#include "pico/stdlib.h"
#include "pico/multicore.h"
#include "hardware/clocks.h"
#include "hardware/dma.h"
#include "hardware/irq.h"
#include "hardware/pio.h"
#include "hardware/pll.h"
#include "hardware/resets.h"
#include "hardware/structs/bus_ctrl.h"
#include "hardware/structs/hstx_ctrl.h"
#include "hardware/structs/hstx_fifo.h"
#include "vga_core.h"
#include "hdmi.h"
#include "link.pio.h"

#define LINES 8
static uint32_t store[LINES + 1][VGA_MARGIN + VGA_MAX_DOTS];           // the last one stays black
static uint32_t blank[2][HDMI_BLANK];                                  // lines without dots: [0] during vertical sync
static const uint32_t *volatile from[LINES]; static volatile uint32_t words[LINES];
static volatile uint32_t drawn, shown;            // lines ready, lines whose output has begun
volatile uint32_t late, resyncs;                  // for a debugger
static int cha, chb;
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

static void output_start(const hdmi_format *f) {
    // HSTX sends two bits a clock and pair, ten a dot: 126 or 135 MHz, from the USB PLL, which nothing else here needs
    if (f->mhz10 == 252) pll_init(pll_usb, 1, 1512 * MHZ, 6, 2); else pll_init(pll_usb, 2, 1350 * MHZ, 5, 2);
    clock_configure_undivided(clk_hstx, 0, CLOCKS_CLK_HSTX_CTRL_AUXSRC_VALUE_CLKSRC_PLL_USB, f->mhz10 * 500000);
    reset_block_num(RESET_HSTX); unreset_block_num_wait_blocking(RESET_HSTX);
    hstx_ctrl_hw->expand_tmds = 5u << HSTX_CTRL_EXPAND_TMDS_L2_NBITS_LSB | HDMI_ROT_R << HSTX_CTRL_EXPAND_TMDS_L2_ROT_LSB |
        5u << HSTX_CTRL_EXPAND_TMDS_L1_NBITS_LSB | HDMI_ROT_G << HSTX_CTRL_EXPAND_TMDS_L1_ROT_LSB |
        5u << HSTX_CTRL_EXPAND_TMDS_L0_NBITS_LSB | HDMI_ROT_B << HSTX_CTRL_EXPAND_TMDS_L0_ROT_LSB;
    hstx_ctrl_hw->expand_shift = 1u << HSTX_CTRL_EXPAND_SHIFT_ENC_N_SHIFTS_LSB | 1u << HSTX_CTRL_EXPAND_SHIFT_RAW_N_SHIFTS_LSB;  // a word a dot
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

static void __not_in_flash_func(core1_main)(void) {
    vga_size now, next; int y = 0; bool running = false; const hdmi_format *f = 0;
    irq_set_exclusive_handler(DMA_IRQ_1, line_done);
    vga_frame(&next);
    for (;;) {
        if (y == 0) {
            now = next; const hdmi_format *g = now.w == 720 ? &hdmi_720 : &hdmi_640;
            if (g != f) {                         // another width: the monitor will need a moment, as with any change of mode
                if (running) { while (drawn != shown + 1) tight_loop_contents(); output_stop(); }
                running = false; f = g; drawn = shown = 0;
                hdmi_blank(f, 0, blank[0]); hdmi_blank(f, 1, blank[1]); hdmi_prefix(f, store[LINES] + VGA_MARGIN - HDMI_PREFIX);
            }
        }
        while (running && drawn - shown >= LINES - 1) tight_loop_contents();
        uint32_t k = drawn % LINES, *o = store[k] + VGA_MARGIN; int p = y - (480 - now.h) / 2;
        if (y >= 480) { from[k] = blank[!(y >= 480 + f->vfront && y < 480 + f->vfront + f->vsync)]; words[k] = HDMI_BLANK; }
        else {
            if (p < 0 || p >= now.h) o = store[LINES] + VGA_MARGIN;
            else if (running && (int32_t)(drawn - shown) < 2) { late++; vga_line(&now, p, 0); }      // no time: what is in the buffer goes out again
            else vga_line(&now, p, o);
            hdmi_prefix(f, o - HDMI_PREFIX); from[k] = o - HDMI_PREFIX; words[k] = HDMI_PREFIX + f->w;
        }
        drawn++; y++;
        if (y == 480) vga_frame(&next);
        if (y == HDMI_LINES) y = 0;
        if (!running && drawn == LINES - 1) { output_start(f); running = true; }
    }
}

// ---- the link ----
#define RING 8192
static uint32_t __attribute__((aligned(RING * 4))) ring[RING];
static int chl; static uint link_off;

static uint32_t link_begin(void) {
    pio_sm_set_enabled(PL, 0, false); pio_sm_clear_fifos(PL, 0); pio_sm_restart(PL, 0);
    pio_sm_exec(PL, 0, pio_encode_jmp(link_off));
    uint32_t at = (dma_channel_hw_addr(chl)->write_addr - (uint32_t)ring) / 4 % RING;
    pio_sm_set_enabled(PL, 0, true);
    return at;
}

int main(void) {
    hw_set_bits(&bus_ctrl_hw->priority, BUSCTRL_BUS_PRIORITY_DMA_R_BITS | BUSCTRL_BUS_PRIORITY_DMA_W_BITS);
    vga_reset();
    link_off = pio_add_program(PL, &link_rx_program);
    for (int i = 20; i < 23; i++) { pio_gpio_init(PL, i); gpio_set_pulls(i, false, true); }
    cha = dma_claim_unused_channel(true); chb = dma_claim_unused_channel(true); chl = dma_claim_unused_channel(true);

    pio_sm_config c = link_rx_program_get_default_config(link_off);
    sm_config_set_in_pins(&c, 21); sm_config_set_in_shift(&c, false, true, 32); sm_config_set_fifo_join(&c, PIO_FIFO_JOIN_RX);
    pio_sm_init(PL, 0, link_off, &c); pio_sm_set_consecutive_pindirs(PL, 0, 20, 3, false);
    dma_channel_config d = dma_channel_get_default_config(chl);
    channel_config_set_read_increment(&d, false); channel_config_set_write_increment(&d, true); channel_config_set_ring(&d, true, 15);
    channel_config_set_dreq(&d, pio_get_dreq(PL, 0, false));
    dma_channel_configure(chl, &d, ring, &PL->rxf[0], dma_encode_endless_transfer_count(), true);
    uint32_t rp = link_begin();
    multicore_launch_core1(core1_main);
    for (;;) {
        uint32_t wp = (dma_channel_hw_addr(chl)->write_addr - (uint32_t)ring) / 4 % RING;
        while (rp != wp) {
            bool ok = vga_word(ring[rp]); rp = (rp + 1) % RING;
            if (!ok) {                            // out of step: the clock never rests inside a word, so wait until it does
                resyncs++;
                for (int quiet = 0; quiet < 40; quiet++) if (gpio_get(20)) quiet = 0;
                rp = wp = link_begin();
            }
        }
    }
}
