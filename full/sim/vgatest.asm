; Boot floppy for the VGA: sets the BIOS's modes with INT 10h, draws in each, and asks the simulation for a
; picture by writing 80h + n to port E9. Every read is compared with a second VGA from outside.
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
; ---- text, 80 columns: every character and every colour
        mode 3
        mov ax, 0xB800
        mov es, ax
        xor di, di
        xor ax, ax
        mov cx, 2000
.t:     stosw
        inc ax
        add ah, 3
        and ah, 0x7F                    ; no blinking
        loop .t
        shot 1
; ---- 40 columns
        mode 1
        mov ax, 0xB800
        mov es, ax
        xor di, di
        mov ax, 0x0141
        mov cx, 1000
.t4:    stosw
        inc al
        inc ah
        and ah, 0x7F
        loop .t4
        shot 2
; ---- CGA graphics
        mode 4
        call fillb8
        shot 3
        mode 6
        call fillb8
        shot 4
; ---- EGA and VGA planar modes
        mode 0x0D
        call planar
        shot 5
        mode 0x0E
        call planar
        shot 6
        mode 0x10
        call planar
        shot 7
        mode 0x12
        call planar
        call chaos
        shot 8
; ---- smooth scrolling and split screen in the last one
        mov dx, 0x3D4
        mov ax, 0x050D                  ; start address low
        out dx, ax
        mov ax, 0x0A0C
        out dx, ax
        shot 9
; ---- 256 colours
        mode 0x13
        mov ax, 0xA000
        mov es, ax
        xor di, di
        xor dx, dx
.y:     xor cx, cx
.x:     mov al, cl
        xor al, dl
        stosb
        inc cx
        cmp cx, 320
        jne .x
        inc dx
        cmp dx, 200
        jne .y
        mov si, 1000                    ; words and double words, read back too
.r:     call rnd
        movzx edi, ax
        and di, 0xFFFC
        call rnd
        mov [es:di], eax
        mov [es:di+1], al
        mov [es:di+2], ax
        mov eax, [es:di]
        dec si
        jnz .r
        mov dx, 0x3C8                   ; a new palette
        xor al, al
        out dx, al
        inc dx
        mov cx, 768
.p:     mov al, cl
        imul ax, cx, 7
        shr al, 2
        out dx, al
        loop .p
        shot 10
; ---- the same unchained, 320 x 200 with four pages
        mode 0x13
        sq 4, 6
        gr 5, 0x40
        gr 6, 5
        mov dx, 0x3D4
        mov ax, 0x0014
        out dx, ax
        mov ax, 0xE317
        out dx, ax
        mov ax, 0xA000
        mov es, ax
        mov bl, 1                       ; each plane its own pattern, all 64 KB
.pl:    mov dx, 0x3C4
        mov ah, bl
        mov al, 2
        out dx, ax
        xor di, di
        mov ecx, 16384
.pf:    call rnd
        and eax, 0x3F3F3F3F
        stosd
        dec ecx
        jnz .pf
        shl bl, 1
        cmp bl, 16
        jne .pl
        mov dx, 0x3D4
        mov ax, 0x400C                  ; show the second page
        out dx, ax
        shot 11
; ---- back to text for the result
        mode 3
        mov si, msg
        mov ah, 0x0E
        mov bx, 7
.m:     lodsb
        or al, al
        jz .e
        mov ah, 0x0E
        int 0x10
        jmp .m
.e:     shot 12
.h:     hlt
        jmp .h
msg:    db 13, 10, "VGA TESTS DONE", 13, 10, 0

fillb8: mov ax, 0xB800
        mov es, ax
        xor di, di
        mov ecx, 4096
.f:     call rnd
        stosd
        dec ecx
        jnz .f
        mov eax, [es:100]
        ret

; colour bars by set/reset, then single bits by the bit mask, all four write modes and both read modes
planar: mov ax, 0xA000
        mov es, ax
        xor di, di
        gr 1, 0x0F
        mov si, 200
.row:   mov bx, si
        mov ah, bl
        shr ah, 2
        and ah, 15
        xor al, al
        mov dx, 0x3CE
        out dx, ax
        mov cx, 40
        rep stosw
        dec si
        jnz .row
        gr 1, 0
        gr 5, 2                         ; write mode 2: colour in, through the bit mask
        mov bp, 300
.dot:   call rnd
        mov di, ax
        and di, 0x3FFF
        shr eax, 16
        mov cl, al
        and cl, 7
        mov ah, 0x80
        shr ah, cl
        mov al, 8
        mov dx, 0x3CE
        out dx, ax
        mov al, [es:di]
        shr eax, 8
        mov [es:di], al
        dec bp
        jnz .dot
        gr 8, 0xFF
        gr 5, 1                         ; write mode 1: copy four planes at once
        push ds
        push es
        pop ds
        mov si, 0
        mov di, 8000
        mov cx, 4000
        rep movsb
        pop ds
        gr 5, 0
        ret

; anything goes: random registers, addresses, sizes
chaos:  mov ax, 0xA000
        mov es, ax
        mov bp, 6000
.l:     call rnd
        test al, 3
        jnz .mem
        shr eax, 8                      ; another register: al index, ah value
        and al, 15
        cmp al, 9
        jae .seq
        cmp al, 6
        je .mem
        cmp al, 5
        jne .o
        and ah, 0x0B
.o:     cmp al, 4
        jb .m4
        jne .g
        and ah, 3
.m4:    cmp al, 3
        jne .m5
        and ah, 0x1F
        jmp .g
.m5:    and ah, 15
.g:     mov dx, 0x3CE
        out dx, ax
        jmp .n
.seq:   and ah, 15
        mov al, 2
        mov dx, 0x3C4
        out dx, ax
        jmp .n
.mem:   mov di, ax
        and di, 0x7FFC
        shr eax, 17
        mov cx, ax
        and ax, 3
        add di, ax
        call rnd
        test cl, 4
        jz .wr
        test cl, 8
        jz .r8
        mov eax, [es:di]
        jmp .n
.r8:    mov al, [es:di]
        jmp .n
.wr:    test cl, 8
        jz .w8
        mov [es:di], eax
        jmp .n
.w8:    mov [es:di], al
.n:     dec bp
        jnz .l
        gr 0, 0
        gr 1, 0
        gr 3, 0
        gr 5, 0
        gr 8, 0xFF
        sq 2, 0x0F
        ret
        times 9*512-($-$$) db 0
        times 1474560-($-$$) db 0
