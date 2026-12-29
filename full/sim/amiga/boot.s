| Boot block: loads the test program and calls it with ExecBase.
        .text
        .long 0x444F5300, 0, 880
        movem.l %d2-%d7/%a2-%a6,-(%sp)
        move.l %a1,%a4
        move.l #0x10000,%d0
        move.l #0x10002,%d1             | chip, cleared
        jsr -198(%a6)
        move.l %d0,%a3
        move.l %a4,%a1
        move.w #2,28(%a1)
        move.l #0x8000,36(%a1)
        move.l %a3,40(%a1)
        move.l #1024,44(%a1)
        jsr -456(%a6)
        move.l %a6,-(%sp)
        jsr (%a3)
        addq.l #4,%sp
1:      bra 1b
