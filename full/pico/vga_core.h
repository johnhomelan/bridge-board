// The picture half of the card's VGA: a copy of video memory and registers, kept up to date by the words
// that full/rtl/vga.v sends, and a routine that draws one scan line from it. Plain C, no Pico code, so that
// the simulation runs exactly the same thing.
#ifndef VGA_CORE_H
#define VGA_CORE_H
#include <stdbool.h>
#include <stdint.h>
#define VGA_MAX_DOTS 752                          // 720 and what sideways scrolling leaves over the edge
#define VGA_MARGIN 32                             // room wanted before a line, for the same reason
#ifndef RAMFUNC
#define RAMFUNC(x) x
#endif
typedef struct { int w, h; } vga_size;            // the picture: 640 or 720 dots, up to 480 lines
extern uint32_t vga_mem[65536];                   // byte n of a word is plane n
extern uint32_t vga_errors;
void vga_reset(void);
bool vga_word(uint32_t w);                        // false: the stream is out of step
void vga_frame(vga_size *t);                      // once a frame, after the last line: takes over registers and start address
// line y of the picture, w dots: bits 5-0 red, 11-6 green, 17-12 blue. out has VGA_MARGIN words before it, which
// it may spoil, and room for VGA_MAX_DOTS. With out = 0 it only keeps count of the line.
void vga_line(const vga_size *t, int y, uint32_t *out);
#endif
