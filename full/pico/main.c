// Video output of the A2000 486 bridgeboard, on a Raspberry Pi Pico 2.
//
// Core 0 takes 32-bit words from the card (vga.pio link_rx, by DMA into a ring) and keeps the copy of video
// memory and registers up to date. Core 1 draws scan lines ahead of the beam into eight buffers, which two
// chained DMA channels feed to the dot output. Everything runs from RAM.
//
// GP0-5 red, GP6-11 green, GP12-17 blue (low bit first), GP18 hsync, GP19 vsync, GP20 clock, GP21-22 data.
#include "pico/stdlib.h"
#include "pico/multicore.h"
#include "hardware/clocks.h"
#include "hardware/dma.h"
#include "hardware/irq.h"
#include "hardware/pio.h"
#include "hardware/structs/bus_ctrl.h"
#include "vga_core.h"
#include "vga.pio.h"

#define LINES 8
static uint32_t store[LINES][VGA_MARGIN + VGA_MAX_DOTS];
#define LINE(n) (store[(n) % LINES] + VGA_MARGIN)
static volatile uint32_t drawn, shown;            // lines finished, lines whose output has begun
volatile uint32_t late, resyncs;                  // for a debugger
static int cha, chb; static uint dots_off;
#define PV pio0
#define PL pio1

static void __not_in_flash_func(line_done)(void) {  // one channel has ended and the other has started: aim the first at the line after
    int ch = dma_channel_get_irq1_status(cha) ? cha : chb;
    dma_channel_acknowledge_irq1(ch);
    shown++;
    dma_channel_set_read_addr(ch, LINE(shown + 1), false);
}

static void output_stop(void) {
    irq_set_enabled(DMA_IRQ_1, false);
    hw_clear_bits(&dma_hw->ch[cha].al1_ctrl, DMA_CH0_CTRL_TRIG_EN_BITS); hw_clear_bits(&dma_hw->ch[chb].al1_ctrl, DMA_CH0_CTRL_TRIG_EN_BITS);
    dma_channel_abort(cha); dma_channel_abort(chb);
    dma_channel_acknowledge_irq1(cha); dma_channel_acknowledge_irq1(chb);
    pio_sm_set_enabled(PV, 0, false); pio_sm_clear_fifos(PV, 0); pio_sm_restart(PV, 0);
}

static void output_start(const vga_timing *t) {
    set_sys_clock_pll((t->clk28 ? 1416 : 1512) * MHZ, 5, 2);          // 141.6 or 151.2 MHz; the link recovers by itself
    pio_sm_config c = dots_program_get_default_config(dots_off);
    sm_config_set_out_pins(&c, 0, 20); sm_config_set_out_shift(&c, true, true, 32); sm_config_set_fifo_join(&c, PIO_FIFO_JOIN_TX);
    PV->instr_mem[dots_off] = pio_encode_out(pio_pins, 20) | pio_encode_delay(t->clk28 ? 4 : 5);
    pio_sm_init(PV, 0, dots_off, &c);
    for (int i = 0; i < 2; i++) {
        int ch = i ? chb : cha; dma_channel_config d = dma_channel_get_default_config(ch);
        channel_config_set_dreq(&d, pio_get_dreq(PV, 0, true)); channel_config_set_chain_to(&d, i ? cha : chb); channel_config_set_high_priority(&d, true);
        dma_channel_configure(ch, &d, &PV->txf[0], LINE(i), t->htot, false); dma_channel_set_irq1_enabled(ch, true);
    }
    irq_set_enabled(DMA_IRQ_1, true);
    pio_sm_set_enabled(PV, 0, true); dma_channel_start(cha);
}

static void __not_in_flash_func(core1_main)(void) {
    vga_timing now, next; int y = 0; bool running = false;
    irq_set_exclusive_handler(DMA_IRQ_1, line_done);
    vga_frame(&now); next = now;
    for (;;) {
        while (running && drawn - shown >= LINES - 1) tight_loop_contents();
        if (running && (int32_t)(drawn - shown) < 1) { late++; drawn++; y++; }        // the beam has caught up: leave a line out
        else { vga_line(&now, y, LINE(drawn)); drawn++; y++; }
        if (y == now.vs) vga_frame(&next);
        if (y >= now.vtot) {
            y = 0;
            bool same = next.htot == now.htot && next.clk28 == now.clk28;
            if (!same && running) { while (drawn != shown + 1) tight_loop_contents(); output_stop(); running = false; }
            now = next;
            if (!running) { drawn = shown = 0; }
        }
        if (!running && drawn == LINES - 1) { output_start(&now); running = true; }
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
    dots_off = pio_add_program(PV, &dots_program); link_off = pio_add_program(PL, &link_rx_program);
    for (int i = 0; i < 20; i++) { pio_gpio_init(PV, i); gpio_set_drive_strength(i, GPIO_DRIVE_STRENGTH_12MA); }
    pio_sm_set_consecutive_pindirs(PV, 0, 0, 20, true);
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
