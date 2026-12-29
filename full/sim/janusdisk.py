# A PC hard disk as Janus keeps it on the Amiga: 512 bytes of header (what MakeAB writes), then the sectors. janusdisk.py mbr.bin out [heads sectors cylinders]
import sys,struct
h,s,c=map(int,sys.argv[3:] or (4,17,20)); n=h*s*c; b=bytearray(open(sys.argv[1],'rb').read())
b[0x1BE:0x1CE]=struct.pack('<8B2I',0x80,1,1,0,1,h-1,s|(c-1>>2&0xC0),c-1&255,s,n-s)          # one FAT12 partition from the second track on
open(sys.argv[2],'wb').write((b'ABOOT\0\0\0'+struct.pack('>HHH',h,s,c)).ljust(512,b'\xf6')+b+bytes(512*(n-1)))
