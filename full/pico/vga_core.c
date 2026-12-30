#include "vga_core.h"
#include <string.h>

uint8_t __attribute__((aligned(4))) vga_fb[VGA_FB];
uint32_t vga_errors;
vga_size vga_next;
static uint32_t pal[256], c256[256];              // red in the low bits
static uint8_t in[4]; static int want, got; static uint8_t kind;

void vga_reset(void) { memset(&vga_next, 0, sizeof vga_next); vga_next.w = vga_next.dots = 640; vga_next.h = 480; vga_next.bytes = 640; vga_next.dark = true; vga_next.rep = 1; want = got = 0; }

// A lost byte shows as a wrong first byte. All colours and the size come again and again, so nothing stays wrong.
bool RAMFUNC(vga_ctl)(uint8_t b) {
    if (!want) {
        if (b == 0xA2) want = 3; else if (b == 0xA3) want = 4; else vga_errors++;
        kind = b; got = 0; return false;
    }
    in[got++] = b; if (got < want) return false;
    want = 0;
    if (kind == 0xA3) { if ((in[1] | in[2] | in[3]) & 0xc0) vga_errors++; else pal[in[0]] = in[1] | in[2] << 6 | in[3] << 12; return false; }
    vga_size n; int k = in[2];
    n.dots = in[0] * 4 & ~7; n.h = in[1] | (k & 3) << 8; n.fmt = k >> 2 & 3; n.dark = k & 0x10; n.dbl = k & 0x20; n.vesa = k & 0x40;
    n.rep = 1; if (n.vesa && n.dots <= 400 && n.h <= 300) { n.dbl = true; n.rep = 2; n.h *= 2; }
    n.bytes = n.fmt ? n.dots * 2 : n.dots; n.w = n.dbl ? n.dots * 2 : n.dots;
    n.w = n.w > 720 ? 800 : n.w > 640 ? 720 : 640;
    if (n.dots == 0 || n.dots * (n.dbl ? 2 : 1) > VGA_MAX_DOTS || n.h < 100 || n.h > (n.vesa ? 600 : 480) || (!n.vesa && n.dots * n.h > VGA_FB) || (k & 0x80)) { n = vga_next; n.dark = true; }   // no mode set yet, or nothing that can be shown
    vga_next = n; return true;
}

void vga_frame(vga_size *t) { *t = vga_next; for (int i = 0; i < 256; i++) c256[i] = pal[i]; }

#ifdef __ARM_ARCH_8M_MAIN__
// Eight dots in about 38 clocks, for the Pico's Cortex-M33. The C below does the same work, and check_timing.py compares the two.
__attribute__((naked, noinline)) static void dots8(uint32_t *o, const uint8_t *s, const uint8_t *end, const uint32_t *pal) {
    __asm volatile("push {r4-r11,lr}\n .balign 8\n 1: ldmia r1!, {r4, r5}\n"
        " uxtb r6, r4\n ldr r6, [r3, r6, lsl #2]\n ubfx r7, r4, #8, #8\n ldr r7, [r3, r7, lsl #2]\n ubfx r8, r4, #16, #8\n ldr r8, [r3, r8, lsl #2]\n lsrs r4, r4, #24\n ldr r9, [r3, r4, lsl #2]\n"
        " uxtb r10, r5\n ldr r10, [r3, r10, lsl #2]\n ubfx r11, r5, #8, #8\n ldr r11, [r3, r11, lsl #2]\n ubfx r12, r5, #16, #8\n ldr r12, [r3, r12, lsl #2]\n lsrs r5, r5, #24\n ldr lr, [r3, r5, lsl #2]\n"
        " stmia r0!, {r6-r12, lr}\n cmp r1, r2\n bne 1b\n pop {r4-r11,pc}\n");
}
#else
static void dots8(uint32_t *o, const uint8_t *s, const uint8_t *end, const uint32_t *pal) { while (s < end) *o++ = pal[*s++]; }
#endif

void RAMFUNC(vga_line)(const vga_size *t, const uint8_t *s, uint32_t *out) {
    int n = t->dots, shown = t->dbl ? n * 2 : n, left = (t->w - shown) / 2;
    if (t->fmt) {                                 // the encoder takes these as they are
        if (t->dark) { memset(out, 0, t->w * 2); return; }
        memset(out, 0, left * 2); memset(out + (left + shown) / 2, 0, (t->w - shown - left) * 2); out += left / 2;
        if (!t->dbl) { memcpy(out, s, n * 2); return; }
        for (const uint32_t *p = (const uint32_t *)s; n > 0; n -= 2) { uint32_t v = *p++; out[0] = (v & 0xffff) | v << 16; out[1] = (v & 0xffff0000) | v >> 16; out += 2; }
        return;
    }
    if (t->dark) { memset(out, 0, t->w * 4); return; }
    if (left) { memset(out, 0, left * 4); memset(out + left + shown, 0, (t->w - shown - left) * 4); out += left; }
    if (t->dbl) for (; n > 0; n -= 4) {
        uint32_t v = *(const uint32_t *)s, q; s += 4;
        q = c256[v & 255]; out[0] = q; out[1] = q; q = c256[v >> 8 & 255]; out[2] = q; out[3] = q;
        q = c256[v >> 16 & 255]; out[4] = q; out[5] = q; q = c256[v >> 24]; out[6] = q; out[7] = q; out += 8;
    } else dots8(out, s, s + n, c256);
}
