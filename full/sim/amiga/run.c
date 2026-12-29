/* c:run for the test floppy: Kickstart has one, AROS's ROM does not, and janus.library starts AutoLoad (and AutoLoad the services) with it.
   The shell has already taken the > and < away; what is left is started in a shell of its own, on NIL:. */
__asm__(".globl _start\n_start: movem.l %d2-%d3/%a2-%a3/%a6,-(%sp)\n move.l %a0,%a2\n move.l %d0,%a3\n move.l 4.w,%a6\n lea dosn(%pc),%a1\n moveq #0,%d0\n jsr -552(%a6)\n tst.l %d0\n beq 9f\n move.l %d0,%a6\n"
        " lea buf(%pc),%a0\n move.l %a3,%d0\n bra 2f\n1: move.b (%a2)+,%d1\n cmp.b #10,%d1\n beq 3f\n move.b %d1,(%a0)+\n2: dbf %d0,1b\n3: clr.b (%a0)\n"         /* the arguments, without the line's end */
        " lea nil(%pc),%a0\n move.l %a0,%d1\n move.l #1005,%d2\n jsr -30(%a6)\n lea tags(%pc),%a3\n move.l %d0,4(%a3)\n lea nil(%pc),%a0\n move.l %a0,%d1\n move.l #1006,%d2\n jsr -30(%a6)\n move.l %d0,12(%a3)\n"
        " lea buf(%pc),%a0\n move.l %a0,%d1\n move.l %a3,%d2\n jsr -606(%a6)\n9: movem.l (%sp)+,%d2-%d3/%a2-%a3/%a6\n moveq #0,%d0\n rts\n"
        " .even\ntags: .long 0x80000021,0,0x80000022,0,0x80000023,1,0\ndosn: .asciz \"dos.library\"\nnil: .asciz \"NIL:\"\n .even\nbuf: .space 300\n");
