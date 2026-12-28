; DOS program: uses the memory above 1 MB the ways DOS programs do, under HIMEM and EMM386. MEMTEST.COM
; extended memory (XMS): a pattern in every megabyte; expanded memory (EMS): every page; upper memory (UMB); and a file read
; from floppy, by DMA, into memory that is not where the program sees it.
        cpu 386
        bits 16
        org 0x100
%macro say 1
        mov dx, %1
        mov ah, 9
        int 0x21
%endmacro
start:  cld
        mov ah, 0x4A                    ; give back what we do not need
        mov bx, 0x1000
        int 0x21
        smsw ax
        test al, 1
        mov dx, m_real
        jz .m
        mov dx, m_v86
.m:     mov ah, 9
        int 0x21
; ---- extended memory
        mov ax, 0x4300
        int 0x2F
        cmp al, 0x80
        mov dx, e_noxms
        jne fail
        mov ax, 0x4310
        int 0x2F
        mov [xms], bx
        mov [xms+2], es
        push ds
        pop es
        mov ah, 8
        call far [xms]
        mov [kb], ax
        call num
        say m_xfree
        mov dx, [kb]
        sub dx, 2048                    ; the rest for expanded memory
        and dx, 0xFC00
        mov [kb], dx
        mov ah, 9
        call far [xms]
        mov [hnd], dx
        or ax, ax
        mov dx, e_alloc
        jz fail
        mov byte [pass], 0
.pass:  xor ebp, ebp                    ; megabyte number
.mb:    mov eax, ebp
        call pattern                    ; what belongs there
        cmp byte [pass], 0
        jne .rd
        mov ax, [hnd]
        mov [mv.dh], ax
        mov word [mv.sh], 0
        mov word [mv.so], buf
        mov [mv.so+2], ds
        call offs
        mov [mv.do], eax
        call move
        jmp .nx
.rd:    mov ax, [hnd]
        mov [mv.sh], ax
        mov word [mv.dh], 0
        mov word [mv.do], buf2
        mov [mv.do+2], ds
        call offs
        mov [mv.so], eax
        call move
        mov si, buf
        mov di, buf2
        mov cx, 512
        repe cmpsd
        mov dx, e_xms
        jne fail
.nx:    inc bp
        mov ax, bp
        shl ax, 10
        cmp ax, [kb]
        jb .mb
        inc byte [pass]
        cmp byte [pass], 2
        jb .pass
        mov ax, bp
        call num
        say m_xms
; ---- expanded memory
        mov ax, 0x3567
        int 0x21
        mov di, 10
        mov si, emsname
        mov cx, 8
        repe cmpsb
        push ds
        pop es
        mov dx, m_noems
        jne near .noems
        mov ah, 0x41
        int 0x67
        or ah, ah
        mov dx, m_noems
        jnz .noems
        mov [frame], bx
        mov ah, 0x42
        int 0x67
        mov ax, bx
        cmp ax, 100
        jbe .few
        mov ax, 100
.few:   mov [pages], ax
        call num
        mov bx, [pages]
        mov ah, 0x43
        int 0x67
        mov [ehnd], dx
        or ah, ah
        mov dx, e_ems
        jnz fail
        mov byte [pass], 0
.ep:    xor bp, bp
.eg:    mov ax, 0x4400                  ; page BP at a different place of the four each time
        mov dx, bp
        add dl, [pass]
        and dl, 3
        mov al, dl
        mov bx, bp
        push dx
        mov dx, [ehnd]
        int 0x67
        pop dx
        or ah, ah
        mov dx, e_ems
        jnz fail
        mov ax, bp
        add al, [pass]
        and ax, 3
        shl ax, 10
        add ax, [frame]
        mov es, ax
        mov eax, ebp
        and eax, 0xFFFF
        add eax, 0x5000
        call pattern2                   ; into buf, 2 KB
        cmp byte [pass], 0
        jne .ev
        mov si, buf
        xor di, di
        mov cx, 512
        rep movsd
        mov si, buf
        mov di, 0x3800
        mov cx, 512
        rep movsd
        jmp .en
.ev:    mov si, buf
        xor di, di
        mov cx, 512
        repe cmpsd
        mov dx, e_emsd
        jne fail
        mov si, buf
        mov di, 0x3800
        mov cx, 512
        repe cmpsd
        jne fail
.en:    inc bp
        cmp bp, [pages]
        jb .eg
        inc byte [pass]
        cmp byte [pass], 2
        jb .ep
        push ds
        pop es
        say m_ems
        mov ax, [frame]                 ; a file straight into expanded memory
        call file
        say m_efile
        mov ah, 0x45
        mov dx, [ehnd]
        int 0x67
        jmp .umb
.noems: mov ah, 9
        int 0x21
; ---- upper memory
.umb:   mov ax, 0x5803
        mov bx, 1
        int 0x21
        mov ax, 0x5801
        mov bx, 0x41
        int 0x21
        mov ah, 0x48
        mov bx, 0x410
        int 0x21
        mov dx, m_noumb
        jc .nou
        cmp ax, 0xA000
        jb .nou
        mov [useg], ax
        call hex
        mov ax, [useg]
        call file
        say m_umb
        jmp .done
.nou:   mov ah, 9
        int 0x21
.done:  mov ax, 0x5801                  ; leave DOS as it was
        xor bx, bx
        int 0x21
        mov ax, 0x5803
        xor bx, bx
        int 0x21
        mov ah, 0x0A
        mov dx, [hnd]
        call far [xms]
        say m_ok
        mov ax, 0x4C00
        int 0x21
fail:   push cs
        pop ds
        mov ah, 9
        int 0x21
        mov ax, 0x4C01
        int 0x21
; ---- 16 KB of TEST.DAT read to AX:0 and compared
file:   mov [fseg], ax
        mov ax, 0x3D00
        mov dx, fname
        int 0x21
        mov dx, e_file
        jc fail
        mov bx, ax
        push ds
        mov ds, [fseg]
        mov cx, 0x4000
        xor dx, dx
        mov ah, 0x3F
        int 0x21
        pop ds
        mov dx, e_file
        jc fail
        cmp ax, 0x4000
        jne fail
        mov ah, 0x3E
        int 0x21
        mov es, [fseg]
        xor di, di
        mov ax, 0x701
        mov cx, 0x2000
.c:     scasw
        mov dx, e_filed
        jne fail
        add ax, 0x1235
        loop .c
        push ds
        pop es
        ret
offs:   mov eax, ebp                    ; megabyte EBP, 2 KB before a changing 4 KB boundary: across two pages
        and eax, 0xFFFF
        mov edx, eax
        shl eax, 20
        and edx, 15
        shl edx, 15
        add eax, edx
        add eax, 0xC00
        ret
move:   push es
        mov ah, 0x0B
        mov si, mv
        call far [xms]
        pop es
        or ax, ax
        jnz .k
        mov al, bl                      ; the driver's reason, after the number of the megabyte
        mov ah, 0
        xchg ax, bp
        call num
        xchg ax, bp
        call hex
        mov dx, e_move
        jmp fail
.k:
        ret
pattern:
pattern2:
        push es
        push ds
        pop es
        mov di, buf
        mov cx, 512
        imul eax, eax, 0x01000193
        xor eax, 0x5A17C0DE
.p:     stosd
        imul eax, eax, 1664525
        add eax, 1013904223
        loop .p
        pop es
        ret
num:    pusha
        mov bx, 10
        xor cx, cx
.a:     xor dx, dx
        div bx
        push dx
        inc cx
        or ax, ax
        jnz .a
.b:     pop dx
        add dl, '0'
        mov ah, 2
        int 0x21
        loop .b
        popa
        ret
hex:    pusha
        mov cx, 4
.h:     rol ax, 4
        push ax
        and al, 15
        cmp al, 10
        sbb al, 0x69
        das
        mov dl, al
        mov ah, 2
        int 0x21
        pop ax
        loop .h
        popa
        ret
m_real: db 'The 486 is in real mode',13,10,'$'
m_v86:  db 'The 486 is in virtual 8086 mode, paging on',13,10,'$'
m_xfree: db ' KB of extended memory free',13,10,'$'
m_xms:  db ' megabytes of XMS written, then read back right',13,10,'$'
m_ems:  db ' pages of EMS written, then read back right',13,10,'$'
m_efile: db 'A file read by floppy DMA into expanded memory is right',13,10,'$'
m_umb:  db ' is the segment of an upper memory block; a file read there is right',13,10,'$'
m_noems: db 'No expanded memory',13,10,'$'
m_noumb: db 'No upper memory',13,10,'$'
m_ok:   db 'MEMTEST FINISHED',13,10,'$'
e_noxms: db 'MEMTEST ERROR: no XMS',13,10,'$'
e_alloc: db 'MEMTEST ERROR: XMS allocation',13,10,'$'
e_move: db ' MEMTEST ERROR: XMS move',13,10,'$'
e_xms:  db 'MEMTEST ERROR: XMS data',13,10,'$'
e_ems:  db 'MEMTEST ERROR: EMS call',13,10,'$'
e_emsd: db 'MEMTEST ERROR: EMS data',13,10,'$'
e_file: db 'MEMTEST ERROR: file',13,10,'$'
e_filed: db 'MEMTEST ERROR: file data',13,10,'$'
emsname: db 'EMMXXXX0'
fname:  db 'A:\TEST.DAT',0
        align 4
mv:     dd 2048
.sh:    dw 0
.so:    dd 0
.dh:    dw 0
.do:    dd 0
xms:    dd 0
kb:     dw 0
hnd:    dw 0
ehnd:   dw 0
frame:  dw 0
pages:  dw 0
useg:   dw 0
fseg:   dw 0
pass:   db 0
        align 4
buf:    equ $
buf2:   equ $+2048
