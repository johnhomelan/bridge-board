; The PC's half of the two-processor test (amiga.sh): a ROM in place of the BIOS. It says it is there, then does what the Amiga asks.
; Shared buffer at D0000: 10 signature, 12 command, 14 done, 16 argument, 18 result, 1A interrupts seen by the PC, 1C interrupts taken by the
; Amiga, 20 lock byte (bit 7: taken), 22 counter behind the lock, 1000-4FFF block.
        cpu 386
        bits 16
        org 0
start:  cli
        cld
        xor ax, ax
        mov ss, ax
        mov sp, 0x7000
        mov es, ax
        mov word [es:0x0B*4], irq3
        mov word [es:0x0B*4+2], 0xF000
        mov al, 0x11
        out 0x20, al
        mov al, 8
        out 0x21, al
        mov al, 4
        out 0x21, al
        mov al, 1
        out 0x21, al
        mov al, 0xF7                    ; IRQ3 only
        out 0x21, al
        mov al, 0xAE                    ; keyboard on
        out 0x64, al
        mov ax, 0xD000
        mov ds, ax
        sti
        mov word [0x10], 0x55AA
next:   mov ax, [0x12]
        cmp ax, [0x14]
        je next
        mov bx, ax
        and bx, 15
        shl bx, 1
        mov cx, [0x16]
        push ax
        call [cs:tab+bx]
        pop ax
        mov [0x14], ax
        jmp next
tab:    dw none, block, sysint, lock_, irqs, key, none, none, none, none, none, none, none, none, none, none
none:   ret
; add up the block, then invert it
block:  mov si, 0x1000
        mov cx, 0x1000
        xor edx, edx
.a:     mov eax, [si]
        add edx, eax
        not eax
        mov [si], eax
        add si, 4
        loop .a
        mov [0x18], dx
        ret
; CX interrupts to the Amiga through port 62, each after the last was taken
sysint: xor bx, bx
.a:     inc bx
        out 0x62, al
.w:     cmp [0x1C], bx
        jne .w
        loop .a
        ret
; CX times: take the lock with XCHG, add one to the counter the long way round, give the lock back
lock_:
.a:     mov al, 0xFF
        xchg al, [0x20]
        test al, 0x80
        jnz .a
        mov ax, [0x22]
        mov dx, cx
        and dx, 7
.p:     dec dx
        jns .p
        inc ax
        mov [0x22], ax
        mov byte [0x20], 0
        loop .a
        ret
irqs:   ret                             ; counted by irq3
key:    in al, 0x64
        test al, 1
        jz key
        in al, 0x60
        mov [0x18], al
        ret
irq3:   push ax
        push ds
        mov ax, 0xD000
        mov ds, ax
        inc word [0x1A]
        mov al, 0x20
        out 0x20, al
        pop ds
        pop ax
        iret
        times 0xFFF0-($-$$) db 0xFF
        jmp 0xF000:start
        times 0x10000-($-$$) db 0
