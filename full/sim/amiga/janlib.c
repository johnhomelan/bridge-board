/* The Amiga's half of the two-processor test (amiga.sh): runs from a boot floppy, under whatever Kickstart is loaded. See pc.asm for the mailbox. */
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned long u32;
int main_(void *exec);
__asm__(".globl _start\n_start: bra main_\n");
#define V(t,a) (*(volatile t *)(a))
u32 __mulsi3(u32 a, u32 b) { u32 r = 0; for (; b; b >>= 1, a <<= 1) if (b & 1) r += a; return r; }
static u32 base; struct st { u32 n[8]; u32 base; };
static void ch(char c) { V(u8, base + 0x60000) = c; }               /* a hole in the card's address space: the emulator prints it */
static void ps(const char *s) { while (*s) ch(*s++); }
static void hx(u32 v, int n) { while (n--) { int d = (v >> (4 * n)) & 15; ch(d < 10 ? '0' + d : 'A' + d - 10); } }
static int bad;
static void ok(const char *w, int good, u32 v) { ps(good ? "ok    " : "FAIL  "); ps(w); ps("  "); hx(v, 8); ch('\n'); if (!good) bad++; }
static void *lib(void *x, const char *n) { register void *a6 __asm__("a6") = x; register const char *a1 __asm__("a1") = n; register u32 d0 __asm__("d0") = 0;
    __asm__ volatile("jsr -552(%%a6)" : "+d"(d0), "+a"(a1) : "a"(a6) : "d1", "a0", "memory", "cc"); return (void *)d0; }
static u8 *finddev(void *x, int m, int p) { register void *a6 __asm__("a6") = x; register void *a0 __asm__("a0") = 0; register long d0 __asm__("d0") = m; register long d1 __asm__("d1") = p;
    __asm__ volatile("jsr -72(%%a6)" : "+d"(d0), "+d"(d1), "+a"(a0) : "a"(a6) : "a1", "memory", "cc"); return (u8 *)d0; }
static void addint(void *x, int n, void *i) { register void *a6 __asm__("a6") = x; register void *a1 __asm__("a1") = i; register long d0 __asm__("d0") = n;
    __asm__ volatile("jsr -168(%%a6)" : "+d"(d0), "+a"(a1) : "a"(a6) : "d1", "a0", "memory", "cc"); }
/* INT2 server: reading the status register clears it. A1 is the data pointer; Z must be clear if the interrupt was ours. */
void srv(void);
__asm__("srv: move.l 32(%a1),%a0\n add.l #0x7FFF1,%a0\n move.b (%a0),%d0\n beq 9f\n btst #7,%d0\n beq 1f\n addq.l #1,(%a1)\n move.l 32(%a1),%a0\n add.l #0x2001C,%a0\n move.w 2(%a1),(%a0)\n"
        "1: btst #4,%d0\n beq 2f\n addq.l #1,4(%a1)\n2: moveq #1,%d0\n rts\n9: moveq #0,%d0\n rts\n");
static int tas(volatile u8 *p) { u8 r; __asm__ volatile("tas %1\n smi %0" : "=d"(r), "+m"(*p) : : "cc"); return !r; }      /* true: it was free and is mine */
#define SH(o) V(u16, base + 0x20000 + (o))                          /* word view: numbers read the same on both sides */
#define REG(r) V(u8, base + 0x7E000 + (r))
static u32 cmd(int c, int arg) { u32 n = 0; SH(0x16) = arg; SH(0x12) = (SH(0x14) & 0xFFF0) + 0x10 + c; return n; }
static int done(void) { u32 n; for (n = 0; n < 3000000; n++) if (SH(0x14) == SH(0x12)) return 1; return 0; }
/* A shell command, run from the startup-sequence after Binddrivers: is Commodore's janus.library there, and does it talk to its PC half? See janus.sh. */
/* lvo(base, offset, d0, d1, a0, a1) */
u32 lvo(void *b, int off, u32 d0_, u32 d1_, u32 a0_, u32 a1_);
__asm__("lvo: movem.l %a2/%a6,-(%sp)\n move.l 12(%sp),%a6\n move.l %a6,%a2\n add.l 16(%sp),%a2\n move.l 20(%sp),%d0\n move.l 24(%sp),%d1\n move.l 28(%sp),%a0\n move.l 32(%sp),%a1\n jsr (%a2)\n movem.l (%sp)+,%a2/%a6\n rts\n");
#ifdef COPY
/* Then DOSServ is started and the PC's AREAD and AWRITE copy files; what arrives is looked at here. See janus.sh. dosc(base, offset, d1, d2, d3) */
u32 dosc(void *b, int off, u32 d1_, u32 d2_, u32 d3_);
__asm__("dosc: movem.l %d2-%d3/%a2/%a6,-(%sp)\n move.l 20(%sp),%a6\n move.l %a6,%a2\n add.l 24(%sp),%a2\n move.l 28(%sp),%d1\n move.l 32(%sp),%d2\n move.l 36(%sp),%d3\n jsr (%a2)\n movem.l (%sp)+,%d2-%d3/%a2/%a6\n rts\n");
static u8 b1[6000], b2[6000];
static int load(void *dos, const char *n, u8 *b) { u32 f = dosc(dos, -30, (u32)n, 1005, 0); int l = -1; if (f) { l = dosc(dos, -42, f, (u32)b, 6000); dosc(dos, -36, f, 0, 0); } return l; }
static void copies(void *exec) {
    void *dos = lib(exec, "dos.library"); int i, a, b, g; if (!dos) return;                  /* the library's AutoLoad starts DOSServ when the PC first asks for it */
#ifdef DISK
    b = load(dos, "PCDrive:drivec", b1); ok("the file that is the PC's hard disk", b == 6000 && b1[0] == 'A' && b1[1] == 'B', b);
#endif
    for (i = 0; i < 3000 && load(dos, "sys:done.txt", b1) <= 0; i++) dosc(dos, -198, 50, 0, 0); ok("the PC's last file came", i < 3000, i);
#ifdef DISK
    dosc(dos, -198, 300, 0, 0); return;                         /* what the PC did to its hard disk is looked at from outside */
#endif
    a = load(dos, "sys:data.bin", b1); b = load(dos, "sys:data2.bin", b2); for (g = a == b && a > 0, i = 0; g && i < a; i++) if (b1[i] != b2[i]) g = 0; ok("a binary file went to the PC and came back the same", g, b);
    b = load(dos, "sys:pc.txt", b2); ps("pc.txt: "); for (i = 0; i < b && i < 200; i++) if (b2[i] == 13) ps("<CR>"); else ch(b2[i]); for (g = b > 0, i = 0; i < b; i++) if (b2[i] == 13) g = 0; ok("a text file from the PC, line ends converted", g, b);
    dosc(dos, -198, 100, 0, 0);
}
#endif
int main_(void *x) {
    void *exec = V(void *, 4), *ex = lib(exec, "expansion.library"); u8 *cd = ex ? finddev(ex, 513, 0x67) : 0, *jb; u32 i; int g; if (!cd) return 20;
    base = V(u32, cd + 32); ps("\nThe Amiga's program runs, after Binddrivers.\n"); if (V(u8, (u32)exec + 297) & 2) { ps("      CacheControl: "); hx(lvo(exec, -648, 0, 0, 0, 0), 8); ps("\n"); } ok("mode register", 1, REG(0x1FF7)); ok("first bytes of the shared memory", 1, V(u32, base));
    jb = lib(exec, "janus.library"); ok("janus.library opens", jb != 0, (u32)jb); if (jb) { ok("its version, 36.83", V(u16, jb + 20) == 36 && V(u16, jb + 22) == 83, V(u32, jb + 20)); }
    for (i = 0; i < 300000 && SH(0x30) != 0x5442; i++) ; ok("the PC half has started: BT", SH(0x30) == 0x5442, SH(0x30)); ok("lock free, 8088Go cleared", V(u16, base) == 0x7F00, V(u16, base)); ok("handler 36.85, library 36.83", SH(0x2E) == 36 && SH(0x2C) == 85 && SH(0x2A) == 36 && SH(0x28) == 83, (u32)SH(0x2C) << 16 | SH(0x28));
    ok("pc.boot at D4000", V(u16, base + 0x4000) == 0x55AA, V(u32, base + 0x4000)); ps("table:"); for (i = 0; i < 0x40; i += 2) { ch(' '); hx(SH(i), 4); } ch('\n');
    if (jb) { u32 p[4]; for (g = 1, i = 0; i < 4; i++) { p[i] = lvo(jb, -60, 100 + i, 1, 0, 0); if (p[i] < base || p[i] >= base + 0x80000) g = 0; } ok("AllocJanusMem gives shared memory", g && p[0] != p[1] && p[1] != p[2], p[0]);
        g = (int)lvo(jb, -84, p[0], 0, 0, 0); ok("JanusMemToOffset", g == (int)((p[0] - base) & 0x1FFFF) || g == (int)((p[0] - base) & 0x3FFF), g); for (i = 0; i < 4; i++) lvo(jb, -66, 100 + i, 0, 0, p[i]); i = lvo(jb, -60, 100, 1, 0, 0); ok("FreeJanusMem gives it back", i == p[0], i); lvo(jb, -66, 100, 0, 0, i); }
#ifdef COPY
    copies(exec);
#endif
    ch(5);                                                       /* the emulator saves the floppies */
    ps(bad ? "JANUS LIBRARY TESTS FAILED\n" : "JANUS LIBRARY TESTS PASSED\n"); ch(4); return 0; }
