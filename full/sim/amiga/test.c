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
static __attribute__((noinline, unused)) u32 caches(void *x, u32 bits, u32 mask) { register void *a6 __asm__("a6") = x; register u32 d0 __asm__("d0") = bits; register u32 d1 __asm__("d1") = mask;
    __asm__ volatile("jsr -648(%%a6)" : "+d"(d0), "+d"(d1) : "a"(a6) : "a0", "a1", "memory", "cc"); return d0; }
/* INT2 server: reading the status register clears it. A1 is the data pointer; Z must be clear if the interrupt was ours. */
void srv(void);
__asm__("srv: move.l 32(%a1),%a0\n add.l #0x7FFF1,%a0\n move.b (%a0),%d0\n beq 9f\n btst #7,%d0\n beq 1f\n addq.l #1,(%a1)\n move.l 32(%a1),%a0\n add.l #0x2001C,%a0\n move.w 2(%a1),(%a0)\n"
        "1: btst #4,%d0\n beq 2f\n addq.l #1,4(%a1)\n2: moveq #1,%d0\n rts\n9: moveq #0,%d0\n rts\n");
static int tas(volatile u8 *p) { u8 r; __asm__ volatile("tas %1\n smi %0" : "=d"(r), "+m"(*p) : : "cc"); return !r; }      /* true: it was free and is mine */
#define SH(o) V(u16, base + 0x20000 + (o))                          /* word view: numbers read the same on both sides */
#define REG(r) V(u8, base + 0x7E000 + (r))
static u32 cmd(int c, int arg) { u32 n = 0; SH(0x16) = arg; SH(0x12) = (SH(0x14) & 0xFFF0) + 0x10 + c; return n; }
static int done(void) { u32 n; for (n = 0; n < 3000000; n++) if (SH(0x14) == SH(0x12)) return 1; return 0; }
int main_(void *exec) {
    static struct st s; static struct { u32 succ, pred; u8 type, pri; const char *name; void *data; void (*code)(void); } is;
    void *ex = lib(exec, "expansion.library"); u8 *cd = ex ? finddev(ex, 513, 0x67) : 0; u32 i, k, v; int g; if (!cd) { V(u16, 0xDFF180) = 0xF00; return 1; }
    base = V(u32, cd + 32); ps("\nThe Amiga's program runs.\n"); ok("card found by Kickstart at", (base & 0xFFFF) == 0, base); ps("      JP2 (I/O space, please) is "); ps(V(u8, cd + 18) & 0x80 ? "off\n" : "fitted\n"); ok("its size", V(u32, cd + 36) == 0x80000 || (V(u8, cd + 16) & 0xC0) == 0x80, V(u32, cd + 36));
#ifdef DCACHE
    { u32 was = caches(exec, DCACHE, 0x100); ps("      CacheControl: the caches were "); hx(was, 8); ps(DCACHE ? ", data cache on\n" : ", data cache off\n"); }
#endif
    for (i = 0; i < 200000 && V(u16, base + 0xFFFE); i++) ;
    /* every kind of access, three views */
    for (i = 0; i < 64; i++) V(u32, base + 0x100 + 4 * i) = 0x01020304 * (i + 1); for (g = 1, i = 0; i < 256; i++) if (V(u8, base + 0x100 + i) != (u8)((0x01020304 * (i / 4 + 1)) >> (24 - 8 * (i & 3)))) g = 0; ok("longs written, bytes read", g, 0);
    for (g = 1, i = 0; i < 128; i++) { u16 a = V(u16, base + 0x100 + 2 * i), b = V(u16, base + 0x20100 + 2 * i); if (a != (u16)(b << 8 | b >> 8)) g = 0; } ok("word view turns the bytes round", g, 0);
    { u32 a[8], b[8]; for (i = 0; i < 8; i++) a[i] = 0x89ABCDEF * (2 * i + 1); __asm__ volatile("movem.l (%0),%%d0-%%d5\n movem.l %%d0-%%d5,(%1)\n movem.l (%1),%%d0-%%d5\n movem.l %%d0-%%d5,(%2)" : : "a"(a), "a"(base + 0x400), "a"(b) : "d0", "d1", "d2", "d3", "d4", "d5", "memory"); for (g = 1, i = 0; i < 6; i++) if (a[i] != b[i]) g = 0; ok("MOVEM out and back", g, 0); }
    V(u8, base + 0x500) = 0; g = tas(&V(u8, base + 0x500)); ok("TAS takes a free byte", g && V(u8, base + 0x500) == 0x80, V(u8, base + 0x500)); ok("and not a taken one", !tas(&V(u8, base + 0x500)), 0);
    /* start the PC */
    for (i = 0x10; i < 0x30; i += 2) SH(i) = 0; s.base = base; is.type = 2; is.pri = 10; is.name = "bridge"; is.data = &s; is.code = srv; REG(0x1FF7) = 0x40; REG(0x1FF9) = 0; v = REG(0x1FF1); addint(exec, 3, &is); REG(0x1FFD) = 0xFE;
    v = REG(0x1FF5); for (i = 0; i < 2000000 && SH(0x10) != 0x55AA; i++) ; ok("the 486 runs after its release", SH(0x10) == 0x55AA, i);
    for (v = 0, i = 0; i < 0x1000; i++) { u32 x = i * 0x9E3779B1; SH(0x1000 + 4 * i) = x; SH(0x1002 + 4 * i) = x >> 16; v += x; } cmd(1, 0); g = done(); ok("16 KB summed by the 486", g && SH(0x18) == (u16)v, SH(0x18));
    for (g = 1, i = 0; i < 0x1000; i++) { u32 x = ~(i * 0x9E3779B1); if (SH(0x1000 + 4 * i) != (u16)x || SH(0x1002 + 4 * i) != (u16)(x >> 16)) g = 0; } ok("and inverted by it", g, 0);
    V(u32, s.n) = 0; cmd(2, 200); g = done(); v = V(u32, s.n); ok("200 interrupts to the Amiga", g && v == 200, v);
    for (g = 1, i = 1; i <= 100 && g; i++) { REG(0x1FFB) = 0xFD; REG(0x1FFB) = 0xFF; for (k = 0; k < 100000 && SH(0x1A) != i; k++) ; if (SH(0x1A) != i) g = 0; } ok("100 interrupts to the 486", g, SH(0x1A));
    REG(0x1FFF) = 0x1E; cmd(5, 0); g = done(); ok("a key", g && (SH(0x18) & 0xFF) == 0x1E, SH(0x18));
    /* A 68020 and up lets go of AS* between TAS's read and its write, and Zorro II has no wire that says they belong together: no card can lock for it */
    if (V(u8, (u32)exec + 297) & 2) { ps("skip  the lock: this processor's TAS is two bus cycles\n"); ps(bad ? "AMIGA TESTS FAILED\n" : "AMIGA TESTS PASSED\n"); ch(4); return 0; }
    V(u8, base + 0x20) = 0; SH(0x22) = 0; cmd(3, 1000); for (g = 1, i = 0; i < 1000 && g; i++) { for (k = 0; k < 500000 && !tas(&V(u8, base + 0x20)); k++) ; if (k == 500000) g = 0; else { v = SH(0x22); for (k = i & 7; k; k--) __asm__ volatile("nop"); SH(0x22) = v + 1; V(u8, base + 0x20) = 0; } }
    k = done(); ok("one counter, both count to 1000 behind a lock", g && k && SH(0x22) == 2000, SH(0x22)); ps(bad ? "AMIGA TESTS FAILED\n" : "AMIGA TESTS PASSED\n"); ch(4); return 0; }
