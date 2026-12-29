# A position-independent program as an Amiga load file: one CODE hunk, with room for its zeros. mkhunk.py in.bin total out
import sys,struct
d=open(sys.argv[1],'rb').read(); d=d.ljust(max(int(sys.argv[2],0),len(d))+3&~3,b'\0'); n=len(d)//4
open(sys.argv[3],'wb').write(struct.pack('>8I',0x3F3,0,1,0,0,n,0x3E9,n)+d+struct.pack('>I',0x3F2))
