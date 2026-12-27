; Self-test in place of a BIOS. Prints one line per test on the colour screen (which lives in the
; Amiga's shared memory) and ends with ALL TESTS PASSED or FAILED. Assemble with nasm -f bin.
        cpu 386
        bits 16
        org 0
%macro say 1
        mov si, %%s
        call puts
        jmp %%e
%%s:    db %1, 0
%%e:
%endmacro
%macro outb 2
        mov dx, %1
        mov al, %2
        out dx, al
%endmacro
start:  cli
        cld
        xor ax, ax
        mov ss, ax
        mov sp, 0x7000
        cmp dword [ss:0x700], 0x52455345
        je .warm
        mov byte [ss:0x710], 0          ; no failures yet
.warm:  mov ax, cs
        mov ds, ax
        mov ax, 0xB800
        mov es, ax
        xor di, di
        mov ax, 0x0720
        mov cx, 2000
        rep stosw
        xor di, di
        ; colour CRTC writes must be seen by the Amiga side
        outb 0x3D4, 0x0C
        outb 0x3D5, 0x5A
        in al, dx
        mov ah, al
        say "crtc    "
        cmp ah, 0x5A
        call verdict
; ---- memory, every size and alignment
        say "ram     "
        mov ax, 0x3000
        mov fs, ax
        mov dword [fs:0], 0x11223344
        mov dword [fs:4], 0x55667788
        mov byte [fs:1], 0xAB
        mov word [fs:3], 0xCDEF         ; crosses a dword
        mov eax, [fs:1]
        cmp eax, 0xCDEF22AB
        jne .r
        mov dword [fs:0x10D], 0x89ABCDEF
        mov ax, [fs:0x10E]
        cmp ax, 0xABCD
        jne .r
        mov ax, [fs:4]
        cmp ax, 0x77CD
.r:     call verdict
; ---- 64 KB pattern
        say "ram 64K "
        mov ax, 0x4000
        push es
        push di
        mov es, ax
        xor di, di
        mov eax, 0x12345678
        mov cx, 0x4000
.f:     stosd
        add eax, 0x9E3779B9
        loop .f
        xor di, di
        mov eax, 0x12345678
        mov cx, 0x4000
.v:     scasd
        jne .vd
        add eax, 0x9E3779B9
        loop .v
        cmp ax, ax
.vd:    pop di
        pop es
        call verdict
; ---- A20 gate through port 92, and memory above 1 MB
        say "a20     "
        xor ax, ax
        mov fs, ax
        mov ax, 0xFFFF
        mov gs, ax
        mov al, 2                       ; A20 on
        out 0x92, al
        mov word [fs:0x500], 0x1111
        mov word [gs:0x510], 0x2222
        cmp word [fs:0x500], 0x1111
        jne .a
        outb 0x64, 0xDD                 ; the gate opens if either source says so: close both
        mov al, 0
        out 0x92, al
        cmp word [gs:0x510], 0x1111
        jne .a
        outb 0x64, 0xDF
        cmp word [gs:0x510], 0x2222
.a:     call verdict
; ---- shared buffer at D0000 (16-bit over the link) and the RAM card at E0000 (8-bit ISA)
        say "shared  "
        mov ax, 0xD000
        call memtest
        call verdict
        say "isa mem "
        mov ax, 0xE000
        call memtest
        call verdict
; ---- ISA I/O widths: 334 is a 16-bit port, 336/337 are 8-bit
        say "isa io  "
        mov dx, 0x334
        in ax, dx
        cmp ax, 0xBEEF
        jne .i
        mov dx, 0x336
        in al, dx
        cmp al, 0x5A
.i:     call verdict
; ---- CMOS and timer
        say "cmos    "
        outb 0x70, 0x40
        mov al, 0xC3
        out 0x71, al
        outb 0x70, 0x41
        mov al, 0x3C
        out 0x71, al
        outb 0x70, 0x40
        in al, 0x71
        cmp al, 0xC3
        call verdict
        say "timer   "
        mov al, 0x34                    ; channel 0, mode 2
        out 0x43, al
        mov al, 0
        out 0x40, al
        out 0x40, al
        call t0
        mov bx, ax
        mov cx, 200
.w:     in al, 0x61
        loop .w
        call t0
        sub bx, ax                      ; it counts down
        cmp bx, 20
        jb .tb
        cmp bx, 2000
        ja .tb
        xor ax, ax
.tb:    call verdict
; ---- interrupts: timer on IRQ0 at 10 kHz, vector 08
        say "irq     "
        xor ax, ax
        mov fs, ax
        mov word [fs:8*4], isr0
        mov [fs:8*4+2], cs
        mov word [fs:0x70*4], isr8
        mov [fs:0x70*4+2], cs
        mov word [fs:0x76*4], isrx
        mov [fs:0x76*4+2], cs
        mov dword [fs:0x600], 0
        mov al, 0x11
        out 0x20, al
        out 0xA0, al
        mov al, 8
        out 0x21, al
        mov al, 0x70
        out 0xA1, al
        mov al, 4
        out 0x21, al
        mov al, 2
        out 0xA1, al
        mov al, 1
        out 0x21, al
        out 0xA1, al
        mov al, 0xFA                    ; IRQ0 and the cascade
        out 0x21, al
        mov al, 0xFE                    ; IRQ8
        out 0xA1, al
        mov al, 0x34
        out 0x43, al
        mov al, 119
        out 0x40, al
        mov al, 0
        out 0x40, al
        outb 0x70, 0x0A                 ; clock chip: 8 kHz periodic
        mov al, 0x23
        out 0x71, al
        outb 0x70, 0x0B
        mov al, 0x42
        out 0x71, al
        outb 0x70, 0x0C                 ; a warm reset leaves the last one pending: read it away
        in al, 0x71
        sti
.q:     hlt
        cmp word [fs:0x600], 10
        jb .q
        cli
        cmp word [fs:0x602], 5          ; IRQ8 must have come too, through the second controller
        jb .qb
        xor ax, ax
.qb:    call verdict
; ---- DMA: channel 1 bytes and channel 5 words, card to memory and back
        say "dma 8 in "
        mov bl, 1
        mov cx, 37
        call dmain
        call verdict
        say "dma16 in "
        mov bl, 5
        mov cx, 41
        call dmain
        call verdict
        say "dma out  "
        mov al, 0x05                    ; mask channel 1
        out 0x0A, al
        out 0x0C, al
        mov al, 0x49                    ; single, read, channel 1
        out 0x0B, al
        mov al, 0x03
        out 0x02, al
        mov al, 0x00
        out 0x02, al                    ; 50003: odd start
        mov al, 5
        out 0x83, al
        mov al, 9
        out 0x03, al
        mov al, 0
        out 0x03, al
        mov al, 1
        out 0x0A, al
        outb 0x330, 10
        outb 0x331, 0x81
        call dmawait
        call verdict
; ---- a warm reset through the keyboard controller must come back here with memory intact
        xor ax, ax
        mov fs, ax
        cmp dword [fs:0x700], 0x52455345
        je .again
        mov dword [fs:0x700], 0x52455345
        mov al, 0xFE
        out 0x64, al
        hlt
.again: say "reset   "
        xor ax, ax
        call verdict
        cmp byte [fs:0x710], 0
        jne .bad
        say "ALL TESTS PASSED"
        cli
        hlt
.bad:   say "TESTS FAILED"
        cli
        hlt

t0:     mov al, 0
        out 0x43, al
        in al, 0x40
        mov ah, al
        in al, 0x40
        xchg al, ah
        ret
isr0:   push ax
        push fs
        xor ax, ax
        mov fs, ax
        inc word [fs:0x600]
        mov al, 0x20
        out 0x20, al
        pop fs
        pop ax
        iret
isr8:   push ax
        push fs
        xor ax, ax
        mov fs, ax
        inc word [fs:0x602]
        mov al, 0x0C
        out 0x70, al
        in al, 0x71
        mov al, 0x20
        out 0xA0, al
        out 0x20, al
        pop fs
        pop ax
        iret
isrx:   iret
; write and check 256 bytes at ax:0000 with bytes, words and dwords; ZF = good
memtest: push es
        push di
        mov es, ax
        xor di, di
        mov cx, 256
        mov al, 7
.a:     stosb
        add al, 29
        loop .a
        mov word [es:0x21], 0xA55A
        mov dword [es:0x43], 0xCAFEF00D
        cmp dword [es:0x43], 0xCAFEF00D
        jne .x
        cmp byte [es:0x44], 0xF0
        jne .x
        cmp word [es:0x21], 0xA55A
        jne .x
        mov al, [es:0x20]
        cmp al, (7 + 29*0x20) & 0xFF
        jne .x
        cmp byte [es:0xFF], (7 + 29*0xFF) & 0xFF
.x:     pop di
        pop es
        ret
; card to memory: bl = 1 or 5, cx = transfers. Checks the data against the card's sequence. ZF = good
dmain:  push es
        push di
        mov ax, 0x5000
        mov es, ax
        cmp bl, 5
        je .w
        mov al, 0x05
        out 0x0A, al
        out 0x0C, al
        mov al, 0x45                    ; single, write, channel 1
        out 0x0B, al
        mov al, 0x00
        out 0x02, al
        mov al, 0x01
        out 0x02, al                    ; 50100
        mov al, 5
        out 0x83, al
        mov al, cl
        dec al
        out 0x03, al
        mov al, 0
        out 0x03, al
        mov al, 1
        out 0x0A, al
        jmp .go
.w:     mov al, 0x05
        out 0xD4, al
        out 0xD8, al
        mov al, 0x45                    ; channel 5
        out 0xD6, al
        mov al, 0x80
        out 0xC4, al
        mov al, 0x80
        out 0xC4, al                    ; word address 28080 = byte 50100
        mov al, 5
        out 0x8B, al
        mov al, cl
        dec al
        out 0xC6, al
        mov al, 0
        out 0xC6, al
        mov al, 1
        out 0xD4, al
.go:    mov dx, 0x330
        mov al, cl
        out dx, al
        inc dx
        mov al, bl
        out dx, al
        call dmawait
        jne .x
        mov di, 0x100
        mov ax, 0x1234
.c:     cmp bl, 5
        je .cw
        cmp al, [es:di]
        jne .x
        inc di
        jmp .n
.cw:    cmp ax, [es:di]
        jne .x
        add di, 2
.n:     mov dx, ax
        shl ax, 2
        add ax, dx
        add ax, 0x1357
        loop .c
        xor ax, ax
.x:     pop di
        pop es
        ret
dmawait: push cx
        mov cx, 20000
        mov dx, 0x337
.w:     in al, dx
        cmp al, 1
        je .k
        loop .w
        or al, 0xFF
.k:     pop cx
        ret
puts:   push ax
.l:     lodsb
        test al, al
        jz .d
        mov ah, 7
        stosw
        jmp .l
.d:     pop ax
        ret
verdict: jne .b
        say "ok"
        jmp .n
.b:     push fs
        push ax
        xor ax, ax
        mov fs, ax
        mov byte [fs:0x710], 1
        pop ax
        pop fs
        say "BAD"
.n:     mov ax, di
        xor dx, dx
        push bx
        mov bx, 160
        div bx
        inc ax
        mul bx
        pop bx
        mov di, ax
        ret
        times 0xFFF0-($-$$) db 0
        jmp 0xF000:start
        db "12/26/26", 0, 0xFC, 0
