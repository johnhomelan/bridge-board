import sys,struct
b=bytearray(open(sys.argv[1],'rb').read().ljust(1024,b'\0')); t=open(sys.argv[2],'rb').read(); assert len(b)==1024 and len(t)<=0x8000
s=0
for w in struct.unpack('>256I',b): s+=w; s=(s&0xffffffff)+(s>>32)
b[4:8]=struct.pack('>I',~s&0xffffffff); open(sys.argv[3],'wb').write((bytes(b)+t).ljust(901120,b'\0'))
