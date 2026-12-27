// HDMI's two everyday formats as command lists for the RP2350's HSTX block. Plain C: the simulation expands the
// same lists and checks the result.
#ifndef HDMI_H
#define HDMI_H
#include <stdint.h>
typedef struct { int w, front, sync, back; int vfront, vsync, vback; int mhz10; } hdmi_format;   // mhz10: dot clock in 0.1 MHz
static const hdmi_format hdmi_640 = { 640, 16, 96, 48, 10, 2, 33, 252 };     // 640 x 480, 800 x 525, 60 Hz
static const hdmi_format hdmi_720 = { 720, 16, 62, 60, 9, 6, 30, 270 };      // 720 x 480, 858 x 525, 60 Hz
#define HDMI_LINES 525
#define HDMI_PREFIX 7                             // command words before the dots of a line
#define HDMI_BLANK 36                             // words of a line without dots
// Command words: a kind and a count. A raw word holds one 10-bit symbol for each of the three pairs; sync goes on
// pair 0, and both syncs are low when active.
#define HSTX_RAW_REPEAT 0x1000u
#define HSTX_TMDS 0x2000u
#define HDMI_CTL(v, h) ((0x354u << 20) | (0x354u << 10) | ((v) ? ((h) ? 0x2abu : 0x154u) : ((h) ? 0x0abu : 0x354u)))
// Where the encoder finds six bits of colour in a dot from vga_core.c: rotated right by this, they are bits 7-2.
#define HDMI_ROT_R 30
#define HDMI_ROT_G 4
#define HDMI_ROT_B 10
static inline void hdmi_prefix(const hdmi_format *f, uint32_t *o) {
    o[0] = HSTX_RAW_REPEAT | f->front; o[1] = HDMI_CTL(1, 1); o[2] = HSTX_RAW_REPEAT | f->sync; o[3] = HDMI_CTL(1, 0);
    o[4] = HSTX_RAW_REPEAT | f->back; o[5] = HDMI_CTL(1, 1); o[6] = HSTX_TMDS | f->w;
}
// In many short pieces, so that the DMA channel stays busy for most of the line and the next one can be aimed in time.
static inline void hdmi_blank(const hdmi_format *f, int v, uint32_t *o) {
    int left = f->back + f->w, k = (HDMI_BLANK - 4) / 2;
    o[0] = HSTX_RAW_REPEAT | f->front; o[1] = HDMI_CTL(v, 1); o[2] = HSTX_RAW_REPEAT | f->sync; o[3] = HDMI_CTL(v, 0); o += 4;
    for (; k > 0; k--) { int n = left / k; *o++ = HSTX_RAW_REPEAT | n; *o++ = HDMI_CTL(v, 1); left -= n; }
}
#endif
