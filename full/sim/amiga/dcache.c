/* c:dcache for the test floppy: switches a 68030's data cache on, as SetPatch does on a real system; Kickstart 3.2 itself leaves it off. */
__asm__(".globl _start\n_start: move.l %a6,-(%sp)\n move.l 4.w,%a6\n move.l #0x100,%d0\n move.l %d0,%d1\n jsr -648(%a6)\n move.l (%sp)+,%a6\n moveq #0,%d0\n rts\n");
