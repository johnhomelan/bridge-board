; Janus start-up ROM for the card's flash, at C8000. nasm -f bin -o janusrom.bin janusrom.asm; sim/mkimage.py puts it into the image and corrects the checksum.
;
; Commodore's bridgeboards do this in their BIOS; an ordinary BIOS does not. janus.library fills the first two bytes of the shared memory with FF,
; lets the PC go and waits until the first one is 00. Then it writes its table, loads the PC's half (pc.boot, an option ROM like any other) at D4000
; and, last of all, puts 7F, an open lock, into the first byte. The BIOS looks for option ROMs from C0000 upwards, so it comes past here first and finds pc.boot afterwards.
; With no library on the other side (the first byte is not FF) or after a warm start (the table is there already) nothing is done.
        cpu 386
        bits 16
        org 0
        db 0x55, 0xAA, 2                ; 1 KB
        jmp near start
start:  pusha
        push ds
        push es
        pushf
        sti
        cld
        push cs
        pop ds
        mov ax, 0xD000
        call try
        jz .out
        mov ax, 0xA000                  ; the buffer's other place
        call try
.out:   popf
        pop es
        pop ds
        popa
        retf
; is the library waiting at segment AX? Z: yes, and it has been dealt with
try:    mov es, ax
        cmp word [es:0], 0xFFFF
        jne .no
        cmp [es:8], ax                  ; a table: the library has been here
        je .no
        mov byte [es:0], 0
        cmp byte [es:0], 0              ; memory at all?
        jne .no
        mov si, m1
        call puts
        xor ax, ax
        mov fs, ax
        mov ecx, [fs:0x46C]
.wait:  cmp byte [es:0], 0x7F       ; not byte 1, "go": that is 00 as soon as the library has wiped its table area, long before it is done
        je .go
        mov eax, [fs:0x46C]
        sub eax, ecx
        cmp eax, 60*18                  ; a minute: pc.boot may come from a floppy
        jb .wait
        mov si, m3
        call puts
        jmp .yes
; The library's own process sets up the list of services a little later: entry 14 of the parameter table at [20]. pc.boot looks for it only once, says
; nothing if it is not there and jumps into nowhere when the first service is announced. Ten seconds are enough.
.go:    mov ecx, [fs:0x46C]
.serv:  mov si, [es:0x20]
        cmp word [es:si+28], 0xFFFF
        jne .ok
        mov eax, [fs:0x46C]
        sub eax, ecx
        cmp eax, 10*18
        jb .serv
.ok:    mov si, m2
        call puts
.yes:   xor ax, ax
        ret
.no:    or al, 1
        ret
puts:   lodsb
        or al, al
        jz .e
        mov ah, 0x0E
        mov bx, 7
        int 0x10
        jmp puts
.e:     ret
m1:     db "Waiting for the Amiga's janus.library ... ", 0
m2:     db "ready", 13, 10, 0
m3:     db "no answer", 13, 10, 0
        times 1024-($-$$) db 0
