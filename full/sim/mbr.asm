; Partition sector for the simulated hard disk: starts the first partition.
        cpu 8086
        bits 16
        org 0x600
        cli
        xor ax, ax
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, 0x7C00
        mov si, sp
        mov di, 0x600
        mov cx, 256
        cld
        rep movsw
        jmp 0:.go
.go:    sti
        mov si, 0x7BE
        mov dl, 0x80
        mov dh, [si+1]
        mov cx, [si+2]
        mov bx, 0x7C00
        mov ax, 0x0201
        int 0x13
        jc .go
        jmp 0:0x7C00
        times 0x1BE-($-$$) db 0
        db 0x80, 1, 1, 0, 1, 15, 63, 7  ; active, FAT12, cylinder 0 head 1 sector 1 to 7/15/63
        dd 63, 8*16*63-63
        times 510-($-$$) db 0
        dw 0xAA55
