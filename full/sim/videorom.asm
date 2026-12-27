; Small CGA text-mode video BIOS for the bridgeboard (option ROM at C0000): INT 10h for 80x25 and
; 40x25 colour text. Text only; graphics modes are set but not drawn. Assemble with nasm -f bin.
        cpu 386
        bits 16
        org 0
        db 0x55, 0xAA, 8                ; 4 KB
        jmp init
BSEG    equ 0x40
MODE    equ 0x49
COLS    equ 0x4A
PLEN    equ 0x4C
PSTART  equ 0x4E
CURS    equ 0x50
CTYPE   equ 0x60
PAGE_   equ 0x62
CRTC    equ 0x63
MSEL    equ 0x65
init:   push ds
        push ax
        xor ax, ax
        mov ds, ax
        mov word [0x10*4], int10
        mov [0x10*4+2], cs
        mov ax, BSEG
        mov ds, ax
        and byte [0x10], 0xCF           ; equipment: 80-column colour
        or  byte [0x10], 0x20
        mov ax, 3
        int 0x10
        pop ax
        pop ds
        retf

tbl:    dw f00, f01, f02, f03, f04, f05, f06, f07, f08, f09, f0a, f0b, none, none, f0e, f0f, none, none, none, f13
int10:  sti
        cld
        cmp ah, 0x13
        ja .no
        push ds
        push es
        pusha
        mov bp, sp                      ; saved registers: di 0 si 2 bp 4 sp 6 bx 8 dx 10 cx 12 ax 14
        mov di, BSEG
        mov ds, di
        mov di, 0xB800
        mov es, di
        movzx di, ah
        shl di, 1
        call [cs:tbl+di]
        popa
        pop es
        pop ds
.no:    iret
none:   ret

crtct:  db 0x71,0x50,0x5A,0x0A,0x1F,0x06,0x19,0x1C,0x02,0x07,0x06,0x07,0,0,0,0
        db 0x38,0x28,0x2D,0x0A,0x1F,0x06,0x19,0x1C,0x02,0x07,0x06,0x07,0,0,0,0
modes:  db 0x2C,0x28,0x2D,0x29,0x2A,0x2E,0x1E
f00:    mov bl, al
        and bl, 0x7F
        cmp bl, 6
        ja .r
        mov [MODE], bl
        mov bh, 0
        mov si, crtct
        mov cx, 80
        mov word [PLEN], 0x1000
        test bl, 2                      ; 2, 3 and 6 are 80 columns wide
        jnz .w
        mov si, crtct+16
        mov cx, 40
        mov word [PLEN], 0x800
.w:     mov [COLS], cx
        mov word [CRTC], 0x3D4
        mov word [PSTART], 0
        mov byte [PAGE_], 0
        mov word [CTYPE], 0x0607
        mov byte [0x84], 24
        mov byte [0x85], 8
        mov dx, 0x3D8
        mov al, [cs:modes+bx]
        and al, 0xF7                    ; blank while the CRTC changes
        out dx, al
        mov dx, 0x3D4
        xor ah, ah
.c:     mov al, ah
        out dx, al
        inc dx
        cs lodsb
        out dx, al
        dec dx
        inc ah
        cmp ah, 16
        jb .c
        mov dx, 0x3D8
        mov al, [cs:modes+bx]
        mov [MSEL], al
        out dx, al
        inc dx
        mov al, 0x30
        mov [0x66], al
        out dx, al
        push ds
        pop es
        xor ax, ax
        mov di, CURS
        mov cx, 8
        rep stosw
        test byte [bp+14], 0x80
        jnz .r
        mov ax, 0xB800
        mov es, ax
        xor di, di
        mov ax, 0x0720
        cmp bl, 4
        jb .f
        xor ax, ax
.f:     mov cx, 0x2000
        rep stosw
        xor dx, dx
        jmp hwcur
.r:     ret

f01:    mov [CTYPE], cx
        mov al, 0x0A
        mov bx, cx
        call crt
        ret
; CRTC registers al, al+1 = bh, bl
crt:    push dx
        mov dx, [CRTC]
        out dx, al
        inc dx
        mov ah, al
        mov al, bh
        out dx, al
        dec dx
        mov al, ah
        inc al
        out dx, al
        inc dx
        mov al, bl
        out dx, al
        pop dx
        ret
; cursor of page bh -> si points at it
curp:   movzx si, bh
        and si, 7
        shl si, 1
        add si, CURS
        ret
f02:    call curp
        mov [si], dx
        cmp bh, [PAGE_]
        jne none
; put the hardware cursor at dx on the current page
hwcur:  mov al, [COLS]
        mul dh
        xor bx, bx
        mov bl, dl
        add bx, ax
        mov ax, [PSTART]
        shr ax, 1
        add bx, ax
        mov al, 0x0E
        jmp crt
f03:    call curp
        mov ax, [si]
        mov [bp+10], ax
        mov ax, [CTYPE]
        mov [bp+12], ax
        ret
f04:    mov byte [bp+15], 0
        ret
f05:    and al, 7
        mov [PAGE_], al
        movzx ax, al
        mul word [PLEN]
        mov [PSTART], ax
        mov bx, ax
        shr bx, 1
        mov al, 0x0C
        call crt
        mov bh, [PAGE_]
        call curp
        mov dx, [si]
        jmp hwcur
; scroll. al lines (0 = clear), bh attribute, ch,cl - dh,dl window
f06:    mov ah, 0
        jmp scroll
f07:    mov ah, 1
scroll: mov cx, [bp+12]
        mov dx, [bp+10]
        push ax
        mov al, [COLS]
        dec al
        cmp dl, al
        jbe .k
        mov dl, al
.k:     pop ax
        cmp dh, 24
        jbe .k2
        mov dh, 24
.k2:    mov bl, dh
        sub bl, ch
        inc bl                          ; rows
        test al, al
        jz .all
        cmp al, bl
        jb .some
.all:   mov al, bl
.some:  sub bl, al                      ; bl rows to move, al rows to clear
        ; first row to write, step
        push bp
        mov bp, 160
        cmp byte [COLS], 80
        je .w
        mov bp, 80
.w:     test ah, ah
        mov ah, ch
        jz .up
        mov ah, dh
        neg bp
.up:    ; di = address of (ah, cl)
        push ax
        push dx
        mov al, [COLS]
        mul ah
        movzx dx, cl
        add ax, dx
        shl ax, 1
        add ax, [PSTART]
        mov di, ax
        pop dx
        pop ax
        sub dl, cl
        inc dl
        movzx dx, dl                    ; width
        push ds
        push es
        pop ds
        ; si = di + al*bp
        mov cl, al
        mov si, di
.a:     add si, bp
        dec cl
        jnz .a
.m:     test bl, bl
        jz .clr
        mov cx, dx
        push si
        push di
        rep movsw
        pop di
        pop si
        add si, bp
        add di, bp
        dec bl
        jmp .m
.clr:   mov ah, bh
        mov bl, al
        mov al, 0x20
.c:     mov cx, dx
        push di
        rep stosw
        pop di
        add di, bp
        dec bl
        jnz .c
        pop ds
        pop bp
        ret
; di = address of the cursor on page bh
addr:   call curp
        mov dx, [si]
        mov al, [COLS]
        mul dh
        movzx di, dl
        add di, ax
        shl di, 1
        push ax
        push dx
        movzx ax, bh
        mul word [PLEN]
        add di, ax
        pop dx
        pop ax
        ret
f08:    call addr
        mov ax, [es:di]
        mov [bp+14], ax
        ret
f09:    push ax
        call addr
        pop ax
        mov ah, bl
        rep stosw
        ret
f0a:    push ax
        call addr
        pop ax
        jcxz .r
.l:     mov [es:di], al
        add di, 2
        loop .l
.r:     ret
f0b:    ret
f0e:    mov bh, [PAGE_]
        call tty
        jmp hwcur
; teletype al on page bh; leaves the new position in dx and in the BIOS data
tty:    call curp
        mov dx, [si]
        cmp al, 13
        je .cr
        cmp al, 10
        je .lf
        cmp al, 8
        je .bs
        cmp al, 7
        je .set
        push ax
        call addr
        pop ax
        mov [es:di], al
        inc dl
        cmp dl, [COLS]
        jb .set
        mov dl, 0
.lf:    inc dh
        cmp dh, 25
        jb .set
        mov dh, 24
        push si
        push dx
        push bx
        pusha
        mov bp, sp
        mov word [bp+12], 0
        mov word [bp+10], 0x184F
        mov bh, 7
        mov ax, 1
        call scroll
        popa
        pop bx
        pop dx
        pop si
.set:   mov [si], dx
        ret
.cr:    mov dl, 0
        jmp .set
.bs:    test dl, dl
        jz .set
        dec dl
        jmp .set
f0f:    mov al, [MODE]
        mov ah, [COLS]
        mov [bp+14], ax
        mov al, [PAGE_]
        mov [bp+9], al
        ret
; string at the caller's es:bp, cx characters, bl attribute, dx position, al bit 0 move cursor, bit 1 attributes inline
f13:    jcxz .r
        call curp
        push word [si]
        mov [si], dx
        push ax
        mov ax, [bp+4]
        mov gs, [bp+16]
        mov si, ax
        pop ax
.l:     push ax
        mov dl, al
        mov al, [gs:si]
        inc si
        mov dh, bl
        test dl, 2
        jz .n
        mov dh, [gs:si]
        inc si
.n:     push si
        push cx
        cmp al, 13
        je .t
        cmp al, 10
        je .t
        push ax
        push dx
        call addr
        pop dx
        mov [es:di+1], dh
        pop ax
.t:     call tty
        pop cx
        pop si
        pop ax
        loop .l
        pop dx
        test al, 1
        jnz .m
        call curp
        mov [si], dx
.m:     call curp
        mov dx, [si]
        jmp hwcur
.r:     ret
        times 4095-($-$$) db 0
        db 0
