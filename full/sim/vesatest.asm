; Boot floppy for the VESA modes: sets each through the VGA BIOS (INT 10h, AX = 4Fxx), fills it a 64 KB bank at a time, scrolls, and reads and
; writes at random places in random banks. Pictures and every read are compared with a second VGA from outside.
        cpu 386
        org 0x7C00
        cli
        xor ax, ax
        mov ds, ax
        mov ss, ax
        mov sp, 0x7C00
        mov es, ax
        sti
        mov ax, 0x0208
        mov bx, 0x7E00
        mov cx, 2
        mov dx, 0
        int 0x13
        jmp main
        times 510-($-$$) db 0
        dw 0xAA55

%macro shot 1
        mov al, 0x80+%1
        call snap
%endmacro
%macro gr 2
        mov ax, (%2)<<8 | %1
        mov dx, 0x3CE
        out dx, ax
%endmacro
%macro sq 2
        mov ax, (%2)<<8 | %1
        mov dx, 0x3C4
        out dx, ax
%endmacro
%macro mode 1
        mov ax, %1
        int 0x10
%endmacro
snap:   out 0xE9, al                    ; the picture is taken 44 ms later, time to send all 256 KB
        mov bp, 24
.o:     mov cx, 9000
.w:     in al, 0x61
        in al, 0x61
        loop .w
        dec bp
        jnz .o
        ret
rnd:    mov eax, [seed]                 ; 32 bits of chance
        imul eax, eax, 1664525
        add eax, 1013904223
        mov [seed], eax
        ror eax, 13
        ret
seed:   dd 12345
main:   cld
%macro vesa 2                           ; mode, bytes in KB
        mov bx, %1
        mov ax, %2
        call one
%endmacro
        mov ax, 0x4F00                  ; what the BIOS says of the card: memory in 64 KB pieces
        mov di, 0x6000
        int 0x10
        mov ax, [0x6012]
        call hex
        vesa 0x101, 300                 ; 640 x 480, 256 colours
        shot 1
        vesa 0x103, 469                 ; 800 x 600, 256 colours
        shot 2
        mov ax, 0x4F07                  ; the picture begins 5 lines down and 8 dots in
        mov bx, 0
        mov cx, 8
        mov dx, 5
        int 0x10
        shot 3
        vesa 0x111, 600                 ; 640 x 480, 65536 colours
        shot 4
        vesa 0x110, 600                 ; 32768 colours
        shot 5
        vesa 0x10E, 125                 ; 320 x 200, 65536 colours
        shot 6
        vesa 0x102, 0                   ; 800 x 600, 16 colours, planar
        shot 7
        mov ax, 0x4F02                  ; a wider picture in memory, with 256 colours
        mov bx, 0x101
        int 0x10
        mov ax, 0x4F06
        mov bx, 0
        mov cx, 1024
        int 0x10
        mov ax, 768
        call fill
        mov ax, 0x4F07
        mov bx, 0
        mov cx, 200
        mov dx, 130
        int 0x10
        shot 8
        mov ax, 0x4F02                  ; all of it in one piece, at E0000000, from protected mode
        mov bx, 0x4101
        int 0x10
        cli
        lgdt [gdtr]
        mov eax, cr0
        or al, 1
        mov cr0, eax
        mov bx, 8
        mov es, bx
        and al, 0xFE
        mov cr0, eax                    ; ES keeps its 4 GB
        mov edi, 0xE0000000
        mov ecx, 76800
        mov eax, 0x03020100
.lf:    mov [es:edi], eax
        add edi, 4
        add eax, 0x04050607
        dec ecx
        jnz .lf
        mov si, 3000
.lr:    call rnd
        mov edi, eax
        and edi, 0x000407FF             ; two banks, few places
        add edi, 0xE0000000
        call rnd
        test al, 1
        jz .lb
        mov [es:edi], ax
.lb:    mov eax, [es:edi]
        dec si
        jnz .lr
        sti
        shot 9
        mode 0x13                       ; back to the everyday ones
        mov ax, 0xA000
        mov es, ax
        xor di, di
        mov cx, 16000
.z:     call rnd
        stosd
        loop .z
        mov eax, [es:0x1234]
        shot 10
        mode 3
        mov si, msg
        mov bx, 7
.m:     lodsb
        or al, al
        jz .e
        mov ah, 0x0E
        int 0x10
        jmp .m
.e:     shot 11
.h:     hlt
        jmp .h
msg:    db 13, 10, "VESA TESTS DONE", 13, 10, 0
hex:    push ax                         ; ax to the log
        mov cx, 4
.l:     rol ax, 4
        push ax
        and al, 15
        add al, '0'
        cmp al, '9'
        jbe .d
        add al, 7
.d:     out 0xE9, al
        pop ax
        loop .l
        mov al, 10
        out 0xE9, al
        pop ax
        ret
one:    push ax
        push bx
        mov ax, 0x4F01                  ; what it says of the mode: attributes, bytes a line
        mov cx, bx
        mov di, 0x6000
        int 0x10
        mov ax, [0x6000]
        call hex
        pop bx
        mov ax, 0x4F02
        int 0x10
        call hex
        pop ax
        or ax, ax
        jnz fill
        mov ax, 0xA000                  ; planar: whole pattern through all planes by set/reset, then bits
        mov es, ax
        gr 1, 0
        xor di, di
        mov ecx, 15000
.p:     mov dx, 0x3C4
        mov ah, cl
        and ah, 15
        mov al, 2
        out dx, ax
        call rnd
        stosd
        loop .p
        sq 2, 15
        ret
; ax KB: rows of a pattern, then 3000 things at random
fill:   mov bp, ax
        xor bx, bx                      ; bank
.b:     call bank
        mov ax, 0xA000
        mov es, ax
        xor di, di
        mov cx, 16384
        cmp bp, 64
        jae .c
        mov cx, bp
        shl cx, 8
        jcxz .r
.c:     call rnd
.w:     add eax, 0x01030507
        test cx, 63
        jnz .s
        rol eax, 3
.s:     stosd
        loop .w
        inc bx
        sub bp, 64
        ja .b
.r:     mov [banks], bx
        mov bp, 3000
.l:     test bp, 63
        jnz .same
        call rnd                        ; another bank now and then
        xor edx, edx
        movzx ecx, word [banks]
        div ecx
        mov bx, dx
        call bank
.same:  call rnd
        mov di, ax
        and di, 0x07FF                  ; few places, so that reads meet what was written and what is in the copy
        shr eax, 16
        mov cx, ax
        call rnd
        test cl, 1
        jz .rd
        test cl, 2
        jz .w1
        mov [es:di], eax
        jmp .n
.w1:    test cl, 4
        jz .w2
        mov [es:di], al
        jmp .n
.w2:    mov [es:di], ax
        jmp .n
.rd:    test cl, 2
        jz .r1
        mov eax, [es:di]
        jmp .n
.r1:    mov al, [es:di]
.n:     dec bp
        jnz .l
        ret
gdt:    dq 0, 0x00CF92000000FFFF
gdtr:   dw 15
        dd gdt
banks:  dw 0
bank:   pusha                           ; through the BIOS, as programs do
        mov dx, bx
        mov ax, 0x4F05
        xor bx, bx
        int 0x10
        popa
        ret
        times 9*512-($-$$) db 0
        times 1474560-($-$$) db 0
