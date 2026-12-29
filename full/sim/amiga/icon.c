/* A small icon.library for the test floppy, only for reading tool types: Kickstart 3.2 has a stub that asks for the Workbench disk's one, and Commodore's
   Binddrivers and AutoLoad look for PRODUCT and AUTOLOAD in icons. GetDiskObject(New), FreeDiskObject, FindToolType and MatchToolValue work; the rest return 0. */
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned long u32;
#define NAME "icon.library"
__asm__(".globl _start\n_start: moveq #-1,%d0\n rts\n .even\n"
        "tag: .word 0x4AFC\n .long tag,last\n .byte 0x80,47,9,0\n .long lname,lid,table\n"
        "table: .long 40,funcs,0,init\n"
        "funcs: .long open,close,none,none, none,none,none,none,none,none,none,none, get,none,free,find,match,none,none,none,none,get,none,-1\n"
        "lname: .asciz \"" NAME "\"\nlid: .asciz \"" NAME " 47.4 (test)\"\n .even\n"
        "init: move.l %a0,-(%sp)\n move.l %d0,%a0\n move.b #9,8(%a0)\n move.l #lname,10(%a0)\n move.b #6,14(%a0)\n move.w #47,20(%a0)\n move.w #4,22(%a0)\n move.l #lid,24(%a0)\n move.l (%sp)+,%a0\n rts\n"
        "open: move.l %a6,%d0\n addq.w #1,32(%a6)\n rts\nclose: subq.w #1,32(%a6)\nnone: moveq #0,%d0\n rts\n"
        "get: move.l %a0,-(%sp)\n jsr c_get\n addq.l #4,%sp\n rts\nfree: move.l %a0,-(%sp)\n jsr c_free\n addq.l #4,%sp\n rts\n"
        "find: movem.l %a0-%a1,-(%sp)\n jsr c_find\n addq.l #8,%sp\n rts\nmatch: movem.l %a0-%a1,-(%sp)\n jsr c_match\n addq.l #8,%sp\n rts\n"
        /* call(library, offset, d0/d1, d1/d2, d2/d3, a1) */
        "call: movem.l %d2-%d3/%a6,-(%sp)\n move.l 16(%sp),%a6\n move.l 24(%sp),%d0\n move.l %d0,%d1\n move.l 28(%sp),%d2\n move.l 32(%sp),%d3\n move.l 36(%sp),%a1\n move.l 20(%sp),%a0\n add.l %a6,%a0\n jsr (%a0)\n movem.l (%sp)+,%d2-%d3/%a6\n rts\n"
        "alloc: move.l %a6,-(%sp)\n move.l 4.w,%a6\n move.l 8(%sp),%d0\n move.l #0x10001,%d1\n jsr -198(%a6)\n move.l (%sp)+,%a6\n rts\n");
u32 call(u32 lib, long off, u32 a, u32 b, u32 c, u32 a1), alloc(u32 n);
#define EXEC (*(u32 *)4)
#define W(p) (*(u16 *)(p))
#define L(p) (*(u32 *)(p))
#define ROOM 8192
static u32 len(const u8 *p) { return (u32)p[0] << 24 | (u32)p[1] << 16 | p[2] << 8 | p[3]; }     /* may be at an odd address */
static char up(char c) { return c >= 'a' && c <= 'z' ? c - 32 : c; }
void c_free(u8 *o) { if (o) call(EXEC, -210, ROOM, 0, 0, (u32)(o - 4)); }           /* FreeMem */
u8 *c_get(const char *name) {
    u8 *m = (u8 *)alloc(ROOM), *o = m + 4, *p, *e; char *path = (char *)m + 7800; u32 dos, f, n = 0, i, *t; static const char ext[] = ".info", dn[] = "dos.library"; if (!m) return 0;
    for (i = 0; name[i] && i < 300; i++) path[i] = name[i]; for (n = 0; n < 6; n++) path[i + n] = ext[n];
    n = 0; dos = call(EXEC, -552, 0, 0, 0, (u32)dn); if (dos) { if ((f = call(dos, -30, (u32)path, 1005, 0, 0))) { n = call(dos, -42, f, (u32)o, 7000, 0); call(dos, -36, f, 0, 0, 0); } call(EXEC, -414, 0, 0, 0, dos); }
    if ((long)n < 78 || W(o) != 0xE310) { c_free(o); return 0; }
    p = o + 78; e = o + n; if (L(o + 66)) p += 56;                                  /* the drawer's window */
    for (i = 0; i < 2; i++) if (L(o + 22 + 4 * i)) { u32 k = 0, h; for (h = W(p + 6) * W(p + 8); h; h--) k += ((W(p + 4) + 15) >> 4) * 2; p += 20 + k; }       /* both pictures */
    if (L(o + 50)) { L(o + 50) = (u32)(p + 4); p += 4 + len(p); }
    if (L(o + 54)) { u32 k = (len(p) >> 2) - 1; p += 4; t = (u32 *)(m + 7100); L(o + 54) = (u32)t; if (k > 100) k = 100; for (; k && p < e; k--) { *t++ = (u32)(p + 4); p += 4 + len(p); } *t = 0; }
    return o; }
const char *c_find(const char **t, const char *n) { const char *a, *b; for (; t && *t; t++) { for (a = *t, b = n; *b && up(*a) == up(*b); a++, b++) ; if (!*b && (*a == '=' || !*a)) return *a ? a + 1 : a; } return 0; }
int c_match(const char *s, const char *v) { const char *b; while (s && *s) { for (b = v; *b && up(*s) == up(*b); s++, b++) ; if (!*b && (!*s || *s == '|')) return 1; while (*s && *s++ != '|') ; } return 0; }
__asm__(".data\nlast: .long 0\n");
