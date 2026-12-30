// HDMI's two everyday formats, and one for the VESA modes of 800 dots, as command lists for the RP2350's HSTX block. Plain C: the simulation expands the
// same lists and checks the result.
#ifndef HDMI_H
#define HDMI_H
#include <stdbool.h>
#include <stdint.h>
typedef struct { int w, front, sync, back; int h, vfront, vsync, vback; int mhz10; int pos; } hdmi_format;   // mhz10: dot clock in 0.1 MHz. pos: sync is high when active
static const hdmi_format hdmi_640 = { 640, 16, 96, 48, 480, 10, 2, 33, 252, 0 };     // 640 x 480, 800 x 525, 60 Hz
static const hdmi_format hdmi_720 = { 720, 16, 62, 60, 480, 9, 6, 30, 270, 0 };      // 720 x 480, 858 x 525, 60 Hz
static const hdmi_format hdmi_800 = { 800, 40, 128, 88, 600, 1, 4, 23, 400, 1 };    // 800 x 600, 1056 x 628, 60 Hz. 400 Mbit/s a pair: the HSTX block then runs a third above its rating
static inline const hdmi_format *hdmi_for(int w) { return w == 800 ? &hdmi_800 : w == 720 ? &hdmi_720 : &hdmi_640; }
static inline int hdmi_lines(const hdmi_format *f) { return f->h + f->vfront + f->vsync + f->vback; }
static inline bool hdmi_vsync(const hdmi_format *f, int y) { return y >= f->h + f->vfront && y < f->h + f->vfront + f->vsync; }
#define HDMI_PREFIX 7                             // command words before the dots of a line
#define HDMI_BLANK 36                             // words of a line without dots
// Command words: a kind and a count. A raw word holds one 10-bit symbol for each of the three pairs; sync goes on
// pair 0.
#define HSTX_RAW_REPEAT 0x1000u
#define HSTX_TMDS 0x2000u
#define HDMI_CTL(v, h) ((0x354u << 20) | (0x354u << 10) | ((v) ? ((h) ? 0x2abu : 0x154u) : ((h) ? 0x0abu : 0x354u)))
// Where the encoder finds the colours, for pairs 0-2 (blue, green, red): so many bits, which are at bit 7 and below once the word is rotated right by rot.
// Colour numbers have become words of 6-6-6 bits (vga_core.c), a word a dot; in the 15- and 16-bit modes the dots go through as they came, two to a word.
typedef struct { int bits[3], rot[3]; } hdmi_colour;
static inline hdmi_colour hdmi_colours(int fmt) {
    static const hdmi_colour c[3] = {{{6, 6, 6}, {10, 4, 30}}, {{5, 5, 5}, {29, 2, 7}}, {{5, 6, 5}, {29, 3, 8}}};
    return c[fmt];
}
static inline void hdmi_prefix(const hdmi_format *f, uint32_t *o) {
    int r = !f->pos;                              // the level at rest
    o[0] = HSTX_RAW_REPEAT | f->front; o[1] = HDMI_CTL(r, r); o[2] = HSTX_RAW_REPEAT | f->sync; o[3] = HDMI_CTL(r, !r);
    o[4] = HSTX_RAW_REPEAT | f->back; o[5] = HDMI_CTL(r, r); o[6] = HSTX_TMDS | f->w;
}
// In many short pieces, so that the DMA channel stays busy for most of the line and the next one can be aimed in time.
static inline void hdmi_blank(const hdmi_format *f, bool sync, uint32_t *o) {
    int r = !f->pos, v = sync ? !r : r, left = f->back + f->w, k = (HDMI_BLANK - 4) / 2;
    o[0] = HSTX_RAW_REPEAT | f->front; o[1] = HDMI_CTL(v, r); o[2] = HSTX_RAW_REPEAT | f->sync; o[3] = HDMI_CTL(v, !r); o += 4;
    for (; k > 0; k--) { int n = left / k; *o++ = HSTX_RAW_REPEAT | n; *o++ = HDMI_CTL(v, r); left -= n; }
}
#endif
