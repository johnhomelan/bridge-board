#include "vga_core.h"
#include <string.h>

uint32_t vga_mem[65536];
uint32_t vga_errors;
static uint8_t sr[8], gr[16], cr[32], ar[32], misc, mask, pas, on;
static uint32_t pal[256];                         // as the pins want it
static uint32_t held; static bool have; static uint32_t idle;

void vga_reset(void) { memset(sr, 0, sizeof sr); memset(gr, 0, sizeof gr); memset(cr, 0, sizeof cr); memset(ar, 0, sizeof ar); mask = 0xff; misc = pas = on = 0; have = false; }

static inline uint32_t fold(uint32_t x) { x ^= x >> 16; x ^= x >> 8; x ^= x >> 4; return (x ^ x >> 2) & 3; }
static const uint32_t lanes[16] = { 0, 0xff, 0xff00, 0xffff, 0xff0000, 0xff00ff, 0xffff00, 0xffffff,
    0xff000000, 0xff0000ff, 0xff00ff00, 0xff00ffff, 0xffff0000, 0xffff00ff, 0xffffff00, 0xffffffff };

static void setreg(uint32_t r, uint32_t d) {
    if (r & 0x100) pal[r & 255] = ((d >> 12) & 63) | (d & 0xfc0) | ((d & 63) << 12);
    else if (r < 0x008) sr[r] = d;
    else if (r == 0x008) misc = d;
    else if (r == 0x009) mask = d;
    else if (r >= 0x010 && r < 0x020) gr[r & 15] = d;
    else if (r >= 0x020 && r < 0x040) cr[r & 31] = d;
    else if (r == 0x055) pas = d;
    else if (r == 0x060) on = d;
    else if (r >= 0x040 && r < 0x060) ar[r & 31] = d;
}

bool RAMFUNC(vga_word)(uint32_t w) {
    if ((w >> 30) == 1 && !have) {                // much the commonest: one byte
        if (fold(w) != 1 || (w & 0x03000000)) { vga_errors++; return false; }
        ((uint8_t *)vga_mem)[((w >> 8) & 0xffff) * 4 + (w >> 26 & 3)] = w; return true;
    }
    if (have) {
        have = false;
        if ((fold(held) ^ fold(w)) != 1) { vga_errors++; return false; }
        uint32_t m = lanes[(held >> 24) & 15], *p = &vga_mem[held & 0xffff];
        *p = (*p & ~m) | (w & m);
        return true;
    }
    switch (w >> 30) {
    case 2: if (w & 0x00ff0000) break;
        held = w; have = true; return true;
    case 3: if (fold(w) != 1 || (w & 0x08000000)) break;
        setreg((w >> 18) & 511, w & 0x3ffff); return true;
    }
    vga_errors++; return false;
}

// ---- drawing ----
static struct {
    uint32_t start, hpel; bool hpel_used; int cw, rep, kind; bool dbl; int rows, step, cur0, cur1, split; uint32_t cursor; uint8_t mode17, ar10, preset; bool word, dword, blank, blink_on, cur_on;
    uint32_t c16[16], fonta, fontb;
} f;
typedef struct { uint32_t d[2]; } two; typedef struct { uint32_t d[4]; } four;
static uint32_t c256[256]; static two pair[256];
static four cell[256][16];                        // four dots of text: by attribute, then by half a byte of the glyph
 static uint32_t frames;
static int redo; static uint32_t ma, scan; static bool half; static int last_y = -2;
enum { TEXT, PLANAR, CGA4, C256 };
static uint32_t spread[256];                      // bit 7 of a byte to nibble 0, ... bit 0 to nibble 7

static uint32_t attr(int i) {
    uint32_t c = ar[i & 15];
    c = (ar[16] & 0x80) ? (c & 15) | ((ar[20] & 15) << 4) : (c & 63) | ((ar[20] & 12) << 4);
    return pal[c & mask] | idle;
}

void vga_frame(vga_timing *t) {
    if (!spread[1]) for (int i = 0; i < 256; i++) for (int b = 0; b < 8; b++) if (i & (0x80 >> b)) spread[i] |= 1u << (4 * b);
    frames++;
    f.rep = (sr[1] & 8) ? 2 : 1; f.cw = (sr[1] & 1) ? 8 : 9;
    f.kind = !(gr[6] & 1) ? TEXT : (gr[5] & 0x40) ? C256 : (gr[5] & 0x20) ? CGA4 : PLANAR;
    if (f.kind != TEXT) f.cw = 8;
    int dot = f.cw * f.rep;
    t->clk28 = (misc & 12) == 4;
    t->htot = (cr[0] + 5) * dot; t->hde = (cr[1] + 1) * dot; t->hs = cr[4] * dot;
    int w = ((cr[5] & 31) - cr[4]) & 31; t->hse = t->hs + (w ? w : 32) * dot;
    if (t->hse > t->htot) t->hse = t->htot;       // 40-column modes end their sync at character 0 of the next line
    t->vtot = (cr[6] | (cr[7] & 1) << 8 | (cr[7] & 0x20) << 4) + 2;
    t->vde = (cr[18] | (cr[7] & 2) << 7 | (cr[7] & 0x40) << 3) + 1;
    t->vs = cr[16] | (cr[7] & 4) << 6 | (cr[7] & 0x80) << 2;
    w = (cr[17] - t->vs) & 15; t->vse = t->vs + (w ? w : 16);
    // a monitor is only given what it can show; until the BIOS has set a mode, 640 x 480 of black
    int lo = t->clk28 ? 880 : 780, hi = t->clk28 ? 920 : 820;
    f.blank = !on || !pas || (sr[1] & 0x20);
    if (t->htot < lo || t->htot > hi || t->hde > 720 || t->hse > t->htot || t->hs < t->hde || t->vtot < 440 || t->vtot > 530 || t->vde > t->vs || t->vse > t->vtot || f.cw * f.rep * (cr[1] + 1) > 720) {
        *t = (vga_timing){ .htot = 800, .hde = 640, .hs = 656, .hse = 752, .vtot = 525, .vde = 480, .vs = 490, .vse = 492 }; f.blank = true; misc |= 0xc0;
    }
    static int seen[8]; int is[8] = { t->htot, t->hde, t->hs, t->hse, misc & 0xc0, 0, 0, 0 };
    if (memcmp(seen, is, sizeof is)) { memcpy(seen, is, sizeof is); redo = 64; }     // every line buffer needs its blanking drawn again
    idle = t->idle = ((misc & 0x40) ? VGA_HSYNC : 0) | ((misc & 0x80) ? VGA_VSYNC : 0);
    f.start = cr[12] << 8 | cr[13]; f.hpel = ar[19] & 15; f.preset = cr[8] & 31; f.mode17 = cr[23]; f.ar10 = ar[16];
    f.dbl = cr[9] & 0x80; f.rows = cr[9] & 31; f.step = cr[19] * 2; f.split = cr[24] | (cr[7] & 0x10) << 4 | (cr[9] & 0x40) << 3;
    f.dword = cr[20] & 0x40; f.word = !(cr[23] & 0x40);
    f.cursor = cr[14] << 8 | cr[15]; f.cur0 = cr[10] & 31; f.cur1 = cr[11] & 31; f.cur_on = !(cr[10] & 0x20) && (frames & 8); f.blink_on = frames & 16;
    f.fonta = ((sr[3] & 0x20) << 8) | ((sr[3] & 0x0c) << 12); f.fontb = ((sr[3] & 0x10) << 9) | ((sr[3] & 3) << 14);
    for (int i = 0; i < 16; i++) f.c16[i] = attr(i & ar[18]);
    for (int i = 0; i < 256; i++) c256[i] = pal[i & mask] | idle;
    // two dots at a time: index is the left dot's colour, then the right one's, as they come out of spread
    for (int i = 0; i < 256; i++) { pair[i].d[0] = f.c16[i & 15]; pair[i].d[1] = f.c16[i >> 4]; }
    if (f.kind == TEXT) for (int a = 0; a < 256; a++) {
        int b = a >> 4, h = a & 15; if (f.ar10 & 8) { b &= 7; if ((a & 0x80) && f.blink_on) h = b; }
        uint32_t bg = f.c16[b], x = bg ^ f.c16[h]; uint32_t *q = cell[a][0].d;
        for (int n = 0; n < 16; n++) { *q++ = bg ^ (x & -(n >> 3 & 1)); *q++ = bg ^ (x & -(n >> 2 & 1)); *q++ = bg ^ (x & -(n >> 1 & 1)); *q++ = bg ^ (x & -(n & 1)); }
    }
}

static inline uint32_t where(uint32_t c) {       // the CRTC's counter to a video memory address
    uint32_t a = f.dword ? c << 2 : f.word ? (c << 1) | ((c >> ((f.mode17 & 0x20) ? 15 : 13)) & 1) : c;
    if (!(f.mode17 & 1)) a = (a & ~0x2000u) | ((scan & 1) << 13);
    if (!(f.mode17 & 2)) a = (a & ~0x4000u) | ((scan & 2) << 13);
    return a & 0xffff;
}

#ifdef __ARM_ARCH_8M_MAIN__
// The two loops that decide whether a line is ready in time, for the Pico's Cortex-M33; about 46 and 51
// clocks for each character. The C below does the same work, and check_timing.py compares the two.
__attribute__((naked, noinline)) static void text_fast(uint32_t *o, const uint32_t *v, const uint32_t *end, uint32_t box, const four (*cells)[16], const uint8_t *fa, const uint8_t *fb) {
    __asm volatile("push {r4-r11,lr}\n ldrd r4, r5, [sp, #36]\n ldr r6, [sp, #44]\n"
        ".balign 8\n 1: ldr r7, [r1], #8\n uxtb r8, r7\n tst r7, #0x800\n ite ne\n addne r9, r5, r8, lsl #7\n addeq r9, r6, r8, lsl #7\n ldrb r9, [r9]\n"
        " and r7, r7, #0xff00\n add r7, r4\n and r10, r9, #0xf0\n add r10, r7\n ldm r10, {r10, r11, r12, lr}\n stm r0!, {r10, r11, r12, lr}\n"
        " and r9, r9, #15\n add r9, r7, r9, lsl #4\n ldm r9, {r10, r11, r12, lr}\n stm r0!, {r10, r11, r12, lr}\n"
        " ldr r7, [r7]\n cmp r3, r8, lsr #5\n it eq\n moveq r7, lr\n str r7, [r0], #4\n cmp r1, r2\n bne 1b\n pop {r4-r11,pc}\n");
}
__attribute__((naked, noinline)) static void planar_fast(uint32_t *o, const uint32_t *v, const uint32_t *end, const uint32_t *spr, const two *prs) {
    __asm volatile("push {r4-r11,lr}\n ldr r4, [sp, #36]\n"
        ".balign 8\n 1: ldr r5, [r1], #4\n uxtb r6, r5\n ldr r6, [r3, r6, lsl #2]\n ubfx r7, r5, #8, #8\n ldr r7, [r3, r7, lsl #2]\n ubfx r8, r5, #16, #8\n ldr r8, [r3, r8, lsl #2]\n"
        " lsrs r5, r5, #24\n ldr r5, [r3, r5, lsl #2]\n orr r6, r6, r7, lsl #1\n orr r6, r6, r8, lsl #2\n orr r6, r6, r5, lsl #3\n"
        " uxtb r7, r6\n add r7, r4, r7, lsl #3\n ldrd r8, r9, [r7]\n ubfx r7, r6, #8, #8\n add r7, r4, r7, lsl #3\n ldrd r10, r11, [r7]\n stm r0!, {r8-r11}\n"
        " ubfx r7, r6, #16, #8\n add r7, r4, r7, lsl #3\n ldrd r8, r9, [r7]\n lsr r7, r6, #24\n add r7, r4, r7, lsl #3\n ldrd r10, r11, [r7]\n stm r0!, {r8-r11}\n"
        " cmp r1, r2\n bne 1b\n pop {r4-r11,pc}\n");
}
#define FAST 1
#else
#define FAST 0
static void text_fast(uint32_t *o, const uint32_t *v, const uint32_t *end, uint32_t box, const four (*cells)[16], const uint8_t *fa, const uint8_t *fb) {}
static void planar_fast(uint32_t *o, const uint32_t *v, const uint32_t *end, const uint32_t *spr, const two *prs) {}
#endif

static void RAMFUNC(text_line)(uint32_t *o, int n) {
    bool usual = f.word && !f.dword && (f.mode17 & 0x23) == 0x23, nine = f.cw == 9; uint32_t box = (f.ar10 & 4) ? 6 : 99;
    const uint8_t *fa = (uint8_t *)&vga_mem[f.fonta + scan] + 2, *fb = (uint8_t *)&vga_mem[f.fontb + scan] + 2; uint32_t c = ma, *start = o; int cells = n;
    if (FAST && f.rep == 1 && usual && nine && c + n < 0x7fff) text_fast(o, &vga_mem[c * 2], &vga_mem[(c + n) * 2], box, cell, fa, fb);
    else if (f.rep == 1 && usual) for (; n > 0; n--) {
        uint32_t v = vga_mem[((c << 1) | (c >> 15)) & 0xffff], ch = v & 255, g = ((v & 0x800) ? fa : fb)[ch * 128];
        const four *t = cell[(v >> 8) & 255], *q = &t[g & 15];
        *(four *)o = t[g >> 4]; *(four *)(o + 4) = *q; o += 8;
        if (nine) *o++ = (ch >> 5 == box) ? q->d[3] : t[0].d[0];
        c = (c + 1) & 0xffff;
    } else for (; n > 0; n--) {
        uint32_t v = vga_mem[where(c)], ch = v & 255, g = ((v & 0x800) ? fa : fb)[ch * 128]; const four *t = cell[(v >> 8) & 255];
        for (int i = 0; i < f.cw; i++) { uint32_t x = i == 8 ? ((ch >> 5 == box) ? t[g & 15].d[3] : t[0].d[0]) : t[i < 4 ? g >> 4 : g & 15].d[i & 3]; for (int k = 0; k < f.rep; k++) *o++ = x; }
        c = (c + 1) & 0xffff;
    }
    uint32_t at = (f.cursor - ma) & 0xffff;
    if (f.cur_on && scan >= (uint32_t)f.cur0 && scan <= (uint32_t)f.cur1 && at < (uint32_t)cells) {
        uint32_t fg = cell[(vga_mem[where(f.cursor)] >> 8) & 255][15].d[0]; int dot = f.cw * f.rep;
        for (int i = 0; i < dot; i++) start[at * dot + i] = fg;
    }
}

static void RAMFUNC(planar_line)(uint32_t *o, int n) {
    uint32_t c = ma; bool plain = !f.dword && !f.word && (f.mode17 & 3) == 3; int rep = f.rep, cga = f.kind == CGA4;
    if (FAST && plain && rep == 1 && !cga && c + n < 0x10000) { planar_fast(o, &vga_mem[c], &vga_mem[c + n], spread, pair); return; }
    while (n-- > 0) {
        uint32_t v = vga_mem[plain ? c : where(c)], x;
        c = (c + 1) & 0xffff;
        if (!cga) x = spread[v & 255] | spread[(v >> 8) & 255] << 1 | spread[(v >> 16) & 255] << 2 | spread[v >> 24] << 3;
        else { x = 0; for (int i = 0; i < 4; i++) { x |= (((v >> (6 - 2 * i)) & 3) | ((v >> (22 - 2 * i)) & 3) << 2) << (4 * i); x |= (((v >> (14 - 2 * i)) & 3) | ((v >> (30 - 2 * i)) & 3) << 2) << (4 * i + 16); } }
        if (rep == 1) {
            two *w = (two *)o; w[0] = pair[x & 255]; w[1] = pair[(x >> 8) & 255]; w[2] = pair[(x >> 16) & 255]; w[3] = pair[x >> 24]; o += 8;
        } else for (int i = 0; i < 8; i++) { uint32_t q = f.c16[x & 15]; x >>= 4; *o++ = q; *o++ = q; }
    }
}

static void RAMFUNC(c256_line)(uint32_t *o, int n) {
    uint32_t c = ma; bool sound = (f.mode17 & 3) == 3, dw = sound && f.dword, plain = sound && !f.dword && !f.word;
    while (n-- > 0) {
        uint32_t v = vga_mem[dw ? (c << 2) & 0xffff : plain ? c : where(c)], q; c = (c + 1) & 0xffff;
        q = c256[v & 255]; o[0] = q; o[1] = q; q = c256[(v >> 8) & 255]; o[2] = q; o[3] = q;
        q = c256[(v >> 16) & 255]; o[4] = q; o[5] = q; q = c256[v >> 24]; o[6] = q; o[7] = q; o += 8;
    }
}

void RAMFUNC(vga_line)(const vga_timing *t, int y, uint32_t *out) {
    uint32_t rest = t->idle ^ ((y >= t->vs && y < t->vse) ? VGA_VSYNC : 0); int x = 0;
    if (y < t->vde) {
        if (y == 0) { ma = f.start; scan = f.preset; half = false; }
        else if (y != last_y) {
            if (y == f.split + 1) { ma = 0; scan = 0; half = false; if (f.ar10 & 0x20) f.hpel = 0; }
            else if (f.dbl && !half) half = true;
            else { half = false; if (scan == (uint32_t)f.rows) { scan = 0; ma = (ma + f.step) & 0xffff; } else scan = (scan + 1) & 31; }
        }
        last_y = y;
        if (!f.blank) {
            int dot = f.cw * f.rep, n = t->hde / dot, pan;
            if (f.kind == C256) pan = f.hpel & 6; else if (f.cw == 9) pan = f.hpel >= 8 ? 0 : f.hpel + 1; else pan = (f.hpel & 7) * f.rep;
            f.hpel_used = pan && t->hde + dot > t->hs; uint32_t *d = out - pan; if (pan) n++;       // what is left of the edge goes into the margin
            if (f.kind == TEXT) text_line(d, n); else if (f.kind == C256) c256_line(d, n); else planar_line(d, n);
            x = t->hde; if (pan && !f.hpel_used) for (int i = 0; i < dot; i++) out[x + i] = rest;
        }
    }
    // the blanking is the same as last time in this buffer, as a rule
    if (out[t->hde] == rest && out[t->hs] == (rest ^ VGA_HSYNC) && out[t->htot - 1] == rest && out[t->hse] == rest && out[t->hse - 1] == (rest ^ VGA_HSYNC) && out[t->hs - 1] == rest && x && !f.hpel_used && !redo) return;
    if (redo) redo--;
    uint32_t *o = out + x, *e = out + t->hs, z = rest;
    while (o < e) *o++ = z;
    for (e = out + t->hse, z = rest ^ VGA_HSYNC; o < e;) *o++ = z;
    for (e = out + t->htot, z = rest; o < e;) *o++ = z;
}
