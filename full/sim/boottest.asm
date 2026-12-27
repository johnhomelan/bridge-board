; Boot floppy for the co-simulation: uses only the BIOS. Reads and writes the floppy (so, DMA), reads
; and writes the hard disk, checks the clock tick and echoes keys. nasm -f bin gives a 1.44 MB image.
; Every sector after the first 8 is filled with a pattern that depends on its number.
        cpu 386
%ifndef WANT_MB
%define WANT_MB 32
%endif
        bits 16
        org 0x7C00
start:  cli
        xor ax, ax
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, 0x7C00
        sti
        mov si, m0
        call puts
        mov ax, 0x0207                  ; the rest of this program
        mov bx, 0x7E00
        mov cx, 2
        mov dx, 0
        int 0x13
        jc bad0
        jmp main
bad0:   mov si, mbad
        call puts
        hlt
        jmp $-1
puts:   lodsb
        test al, al
        jz .r
        mov ah, 0x0E
        mov bx, 7
        int 0x10
        jmp puts
.r:     ret
ok:     mov si, mok
        jnc puts
        mov al, ah                      ; the BIOS error code
        aam 16
        add ax, 0x4141                  ; as two letters, A = 0
        push ax
        mov al, ah
        call putc
        pop ax
        call putc
        mov si, mbad
        mov byte [fail], 1
        jmp puts
putc:   mov ah, 0x0E
        mov bx, 7
        int 0x10
        ret
m0:     db "Boot sector running", 13, 10, 0
mok:    db "ok", 13, 10, 0
mbad:   db "BAD", 13, 10, 0
fail:   db 0
        times 510-($-$$) db 0
        dw 0xAA55

%macro test 1
        mov si, %%s
        call puts
        jmp %%e
%%s:    db %1, 0
%%e:
%endmacro
; fill or check 512 bytes at es:di for sector ax. CF = wrong
check:  push cx
        mov cx, 256
        mov dx, ax
        imul dx, 0x1235
.l:     cmp [es:di], dx
        jne .b
        add dx, 0x0701
        add di, 2
        loop .l
        clc
        jmp .r
.b:     stc
.r:     pop cx
        ret
main:   test "floppy, whole track by DMA   "
        mov ax, 0x1000
        mov es, ax
        mov ax, 0x0212                  ; 18 sectors, track 1 head 0
        xor bx, bx
        mov cx, 0x0101
        mov dx, 0
        int 0x13
        jc .f1
        xor di, di
        mov ax, 36
.c1:    call check
        jc .f1
        inc ax
        cmp ax, 54
        jb .c1
        clc
.f1:    call ok
        test "floppy, last sector          "
        mov ax, 0x0201
        xor bx, bx
        mov cx, 0x4F12
        mov dx, 0x0100
        int 0x13
        jc .f2
        xor di, di
        mov ax, 2879
        call check
.f2:    call ok
        test "floppy, write and read back  "
        mov di, 0
        mov cx, 256
        mov ax, 0xBEE5
.w:     mov [es:di], ax
        add ax, 0x1111
        add di, 2
        loop .w
        mov ax, 0x0301
        mov bx, 0
        mov cx, 0x2805
        mov dx, 0x0100
        int 0x13
        jc .f3
        mov ax, 0x0201
        mov bx, 0x400
        mov cx, 0x2805
        mov dx, 0x0100
        int 0x13
        jc .f3
        push ds
        push es
        pop ds
        xor si, si
        mov di, 0x400
        mov cx, 256
        repe cmpsw
        pop ds
        clc
        je .f3
        stc
.f3:    call ok
        test "hard disk, 16 sectors        "
        mov ax, 0x0210
        xor bx, bx
        mov cx, 0x0002
        mov dx, 0x0080
        int 0x13
        jc .f4
        xor di, di
        mov ax, 1
.c4:    call check
        jc .f4
        inc ax
        cmp ax, 17
        jb .c4
        clc
.f4:    call ok
        test "hard disk, write and read    "
        mov word [es:0], 0x1234
        mov word [es:510], 0x5678
        mov ax, 0x0301
        xor bx, bx
        mov cx, 0x0109
        mov dx, 0x0380
        int 0x13
        jc .f5
        mov ax, 0x0201
        mov bx, 0x600
        mov cx, 0x0109
        mov dx, 0x0380
        int 0x13
        jc .f5
        cmp word [es:0x600], 0x1234
        jne .b5
        cmp word [es:0x7FE], 0x5678
        clc
        je .f5
.b5:    stc
.f5:    call ok
        test "timer tick                   "
        mov ah, 0
        int 0x1A
        mov di, dx
        mov ebp, 2000000
.t:     mov ah, 0
        int 0x1A
        cmp dx, di
        clc
        jne .f6
        dec ebp
        jnz .t
        stc
.f6:    call ok
        test "every 8 MB bank of memory    "
        mov ax, 0xE801                  ; AX = KB from 1 to 16 MB, BX = 64 KB blocks above
        int 0x15
        jc near .fm
        shr ax, 10
        shr bx, 4
        add ax, bx
        inc ax                          ; MB
        mov [mb], al
        aam
        add ax, 0x3030
        push ax
        mov al, ah
        call putc
        pop ax
        call putc
        mov al, ' '
        call putc
        cmp byte [mb], WANT_MB
        jne near .bm
        ; the BIOS block move puts a different block in the last KB of every bank, then all are read back
        mov byte [bank], 0
.mw:    call blk
        mov al, [bank]
        xor al, 0xA5
        mov di, 0x2000
        mov cx, 1024
        rep stosb
        mov si, up
        call move
        jc .fm
        inc byte [bank]
        call more
        jb .mw
        mov byte [bank], 0
.mr:    call blk
        xor ax, ax
        mov di, 0x2000
        mov cx, 512
        rep stosw
        mov si, down
        call move
        jc .fm
        mov al, [bank]
        xor al, 0xA5
        mov di, 0x2000
        mov cx, 1024
        repe scasb
        jne .bm
        inc byte [bank]
        call more
        jb .mr
        clc
        jmp .fm
.bm:    stc
.fm:    call ok
        jmp memrep
mb:     db 0
bank:   db 0
more:   mov al, [bank]                  ; CF set while there is another bank
        shl al, 3
        cmp al, [mb]
        ret
blk:    movzx eax, byte [bank]          ; the last KB of this bank, into both descriptor tables
        inc ax
        shl eax, 23
        sub eax, 1024
        mov [up+0x1A], ax
        mov [down+0x12], ax
        shr eax, 16
        mov [up+0x1C], al
        mov [up+0x1F], ah
        mov [down+0x14], al
        mov [down+0x17], ah
        ret
move:   push es
        push ds
        pop es
        mov ah, 0x87
        mov cx, 512
        int 0x15
        pop es
        ret
        align 4
up:     times 16 db 0
        dw 0xFFFF, 0x2000
        db 1, 0x93, 0, 0
        dw 0xFFFF, 0
        db 0, 0x93, 0, 0
        times 16 db 0
down:   times 16 db 0
        dw 0xFFFF, 0
        db 0, 0x93, 0, 0
        dw 0xFFFF, 0x2000
        db 1, 0x93, 0, 0
        times 16 db 0
memrep:
        test "memory reported              "
        int 0x12
        cmp ax, 639                     ; the BIOS keeps 1 KB
        jb .b7
        mov ah, 0x88
        int 0x15
        cmp ax, 7168-64
        jb .b7
        clc
        jmp .f7
.b7:    stc
.f7:    call ok
        cmp byte [fail], 0
        jne .bad
        test "BOOT TESTS PASSED - type: "
.k:     mov ah, 0
        int 0x16
        cmp al, 13
        je .d
        mov ah, 0x0E
        mov bx, 7
        int 0x10
        jmp .k
.d:     test " - goodbye"
.h:     hlt
        jmp .h
.bad:   test "BOOT TESTS FAILED"
        jmp .h
        times 8*512-($-$$) db 0
%assign n 8
%rep 2880-8
%assign w (n*0x1235) & 0xFFFF
%rep 256
        dw w
%assign w (w+0x0701) & 0xFFFF
%endrep
%assign n n+1
%endrep
