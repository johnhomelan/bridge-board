; The first sector of the PC hard disk in janus.sh: starts the active partition. The partition table is janusdisk.py's.
        cpu 8086
        bits 16
        org 0x600
        cli
        xor ax, ax
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, 0x7C00
        sti
        cld
        mov si, sp
        mov di, 0x600
        mov cx, 256
        rep movsw
        jmp 0:up
up:     mov si, 0x7BE                   ; only the first entry is used
        mov dh, [si+1]
        mov cx, [si+2]
        mov dl, 0x80
        mov bx, 0x7C00
        mov ax, 0x0201
        int 0x13
        jc up
        jmp 0:0x7C00
        times 0x1FE-($-$$) db 0
        dw 0xAA55
