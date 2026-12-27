# Flash image for the card: mkimage.py out.bin address=file ... e.g. F0000=bios.bin C0000=video.rom
# 4 bytes of header (42 42, then a bit per 16 KB block that is shadowed), then C0000-FFFFF.
import sys
m=bytearray(b'\xff'*0x40000); s=0
for a in sys.argv[2:]:
    ad,f=a.split('='); ad=int(ad,16); d=bytearray(open(f,'rb').read())
    if d[:2]==b'\x55\xaa': d[-1]=(d[-1]-sum(d))&255      # option ROMs must add up to 0
    assert 0xC0000<=ad and ad+len(d)<=0x100000,a
    m[ad-0xC0000:ad-0xC0000+len(d)]=d
    for b in range((ad-0xC0000)>>14,((ad+len(d)-1-0xC0000)>>14)+1): s|=1<<b
open(sys.argv[1],'wb').write(bytes([0x42,0x42,s&255,s>>8])+m)
