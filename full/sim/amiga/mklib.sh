#!/bin/sh
# mklib.sh source.c out: an Amiga program with relocations. Linked at two addresses; the longs that differ are the ones to relocate.
set -e
X=m68k-linux-gnu; for a in 0 0x100000; do $X-gcc -m68000 -Os -ffreestanding -fno-builtin -fno-delete-null-pointer-checks -fno-toplevel-reorder -nostdlib -fomit-frame-pointer -fno-pic -no-pie -Wl,-Ttext=$a,--entry=_start,-N -o lib.elf "$1" 2> lib.err || { cat lib.err; exit 1; }
$X-objcopy -O binary -R .note* -R .comment lib.elf lib$a.bin; done
python3 - "$2" <<'P'
import sys,struct
a,b=open('lib0.bin','rb').read(),open('lib0x100000.bin','rb').read(); a+=bytes(-len(a)%4); b+=bytes(-len(b)%4); r=[]; i=0; w=lambda d,i:struct.unpack('>I',d[i:i+4])[0]
while i<len(a)-3:
    if w(b,i)-w(a,i)==0x100000: r.append(i); i+=4
    else: assert a[i:i+2]==b[i:i+2],hex(i); i+=2
n=len(a)//4; L=[0x3F3,0,1,0,0,n,0x3E9,n]; open(sys.argv[1],'wb').write(struct.pack('>8I',*L)+a+(struct.pack('>%dI'%(len(r)+4),0x3EC,len(r),0,*r,0) if r else b'')+struct.pack('>I',0x3F2)); print(len(a),'bytes,',len(r),'relocations')
P
