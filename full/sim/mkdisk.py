# 4 MB hard disk image for boottest.asm: sector n holds the same pattern as sector n of the floppy.
import struct,sys
o=bytearray()
for n in range(8*16*63): o+=struct.pack('<256H',*(((n*0x1235)+i*0x701)&0xffff for i in range(256)))
open(sys.argv[1],'wb').write(o)
