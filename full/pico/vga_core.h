// The picture half of the card's VGA: a copy of video memory and registers, kept up to date by the words
// that full/rtl/vga.v sends, and a routine that draws one scan line from it. Plain C, no Pico code, so that
// the simulation runs exactly the same thing.
#ifndef VGA_CORE_H
#define VGA_CORE_H
#include <stdbool.h>
#include <stdint.h>
#define VGA_MAX_DOTS 960
#define VGA_MARGIN 32                             // room wanted before a line, for sideways scrolling
#define VGA_HSYNC (1u << 18)
#define VGA_VSYNC (1u << 19)
#ifndef RAMFUNC
#define RAMFUNC(x) x
#endif
typedef struct {
    int htot, hde, hs, hse, vtot, vde, vs, vse;   // dots and lines: total, end of picture, sync start and end
    bool clk28;                                   // 28.32 MHz dot clock instead of 25.2
    uint32_t idle;                                // the sync bits outside sync, for this polarity
} vga_timing;
extern uint32_t vga_mem[65536];                   // byte n of a word is plane n
extern uint32_t vga_errors;
void vga_reset(void);
bool vga_word(uint32_t w);                        // false: the stream is out of step
void vga_frame(vga_timing *t);                    // at the start of vertical sync: takes over start address and timing
// one line of dots: bits 5-0 red, 11-6 green, 17-12 blue, then the two syncs. out has VGA_MARGIN words before it
// and room for VGA_MAX_DOTS.
void vga_line(const vga_timing *t, int y, uint32_t *out);
#endif
