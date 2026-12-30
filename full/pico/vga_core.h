// The picture half of the card's VGA: takes what the video FPGA (full/rtl/fpga_video.v) sends and draws lines of it.
// Plain C, no Pico code, so that the simulation runs exactly the same thing.
//
// The dots of a VGA picture arrive as colour numbers and go into vga_fb, w x h of them, by DMA; vga_ctl() is given the
// control bytes and says when a picture is about to begin. In VESA modes the FPGA sends a line when it is asked to,
// and only the lines next to be shown are held.
#ifndef VGA_CORE_H
#define VGA_CORE_H
#include <stdbool.h>
#include <stdint.h>
#define VGA_MAX_DOTS 800
#define VGA_FB (720 * 480)
#define VGA_LINE_BYTES 1600                       // the longest line in a VESA mode
#ifndef RAMFUNC
#define RAMFUNC(x) x
#endif
typedef struct {
    int w, h;                                     // the picture on the screen: 640, 720 or 800 dots
    int dots, bytes;                              // what comes for each line
    int rep;                                      // times each line is shown
    int fmt; bool dbl, dark, vesa;                // fmt 0: colour numbers, 1: 15 bits, 2: 16 bits
} vga_size;
extern uint8_t vga_fb[VGA_FB];
extern uint32_t vga_errors;
void vga_reset(void);
bool vga_ctl(uint8_t b);                          // true: vga_next says what comes now
extern vga_size vga_next;
void vga_frame(vga_size *t);                      // once a frame, after the last line: takes over size and colours
// Line y of the picture is line y / t->rep of what comes. One line, t->w dots: a word each, bits 5-0 red, 11-6 green, 17-12 blue, or in the 15- and
// 16-bit modes two to a word. src: its bytes, in vga_fb or as asked for.
void vga_line(const vga_size *t, const uint8_t *src, uint32_t *out);
#endif
