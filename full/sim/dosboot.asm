; Boot sector for the FreeDOS test floppy: loads KERNEL.SYS, which must be the first file on a fresh
; 1.44 MB floppy (so in one piece from sector 33), to 0060:0000 and starts it with the drive in BL.
        cpu 8086
        bits 16
        org 0x7C00
        jmp short start
        nop
        times 0x3E-($-$$) db 0          ; the disk's parameters are left as mformat wrote them
start:  cli
%ifdef A20OFF
        in al, 0x92                     ; so that HIMEM has to find out how to switch it
        and al, 0xFC
        out 0x92, al
.kw:    in al, 0x64
        test al, 2
        jnz .kw
        mov al, 0xDD                    ; and the keyboard controller's switch
        out 0x64, al
%endif
        xor ax, ax
        mov ds, ax
        mov ss, ax
        mov sp, 0x7C00
        mov ax, 0x1FE0                  ; the kernel will cover 7C00, so move up to 27A00
        mov es, ax
        mov si, sp
        mov di, sp
        mov cx, 256
        cld
        rep movsw
        jmp 0x1FE0:.up
.up:    mov ds, ax
        mov ss, ax
        sti
        mov [drv], dl
        mov ax, 0x60
        mov es, ax
        mov si, 33                      ; first sector of the data area
        mov di, SECTORS
.l:     mov ax, si
        xor dx, dx
        mov bx, 18
        div bx
        mov cl, dl
        inc cl
        xor dx, dx
        shr ax, 1
        adc dl, 0
        mov ch, al
        mov dh, dl
        mov dl, [drv]
        xor bx, bx
        mov ax, 0x0201
        int 0x13
        jc .l
        mov ax, es
        add ax, 32
        mov es, ax
        inc si
        dec di
        jnz .l
        mov bl, [drv]
        jmp 0x60:0
drv:    db 0
        times 510-($-$$) db 0
        dw 0xAA55
