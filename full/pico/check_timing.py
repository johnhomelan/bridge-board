# Two checks of the Pico firmware without a Pico. Needs unicorn, capstone, arm-none-eabi-gcc.
#  1. link_rx in link.pio against the FPGA's wires, with any phase between the clocks, clock error and skew.
#  2. processor cycles for each kind of scan line and each word, from the compiled code: every instruction is run in
#     an emulator and priced by the Cortex-M4's timing table (Arm prints none for the M33, a similar machine).
import os,random,struct,subprocess,sys
R=os.path.dirname(os.path.abspath(__file__)); bad=0
def link(mhz,skew,ppm,seed):
    rnd=random.Random(seed); words=[rnd.getrandbits(32) for _ in range(40)]; t=100+rnd.random()*40; ev=[(0,0,0)]; clk=0; T=20*(1+ppm*1e-6)
    for w in words:
        for i in range(16):
            clk^=1; b=w>>(30-2*i)&3; ev.append((t,'c',clk)); ev.append((t+skew,'d',b)); t+=T
        t+=T*rnd.choice((1,2,5))
    ev=sorted(ev[1:],key=lambda e:e[0]); p=1000/mhz; now=0; i=0; c=d=0; s1=s2=(0,0); pc=0; isr=n=0; got=[]
    while now<t+200:
        while i<len(ev) and ev[i][0]<=now:
            if ev[i][1]=='c': c=ev[i][2]
            else: d=ev[i][2]
            i+=1
        s2,s1=s1,(c,d)                                   # two flip-flops on every input
        if pc in(0,2):
            if s2[0]==(1 if pc==0 else 0): pc+=1
        else:
            isr=(isr<<2|s2[1])&0xffffffff; n+=1; pc=(pc+1)%4
            if n==16: got.append(isr); n=0
        now+=p
    return got==words
for mhz in(150,):
    ok=[s for s in [x/2 for x in range(-24,25)] if all(link(mhz,s,ppm,k) for k in range(40) for ppm in(-100,100))]
    print(f'link at {mhz} MHz: right with data from {min(ok)} to {max(ok)} ns after the clock edge' if ok else 'link fails'); bad|=not ok or min(ok)>-3 or max(ok)<3
from unicorn import *; from unicorn.arm_const import *; from capstone import *
O='/tmp/vgacyc'; os.makedirs(O,exist_ok=True)
open(O+'/t.ld','w').write('ENTRY(vga_line) SECTIONS{ .text 0x20000000:{*(.text*) *(.rodata*)} .data :{*(.data*)} .bss :{*(.bss*) *(COMMON)} }')
subprocess.check_call(['arm-none-eabi-gcc','-O3','-mcpu=cortex-m33','-mthumb','-nostartfiles','-T',O+'/t.ld',R+'/vga_core.c','-o',O+'/t.elf','-lc','-lnosys'],stderr=subprocess.DEVNULL)
sym={l.split()[2]:int(l.split()[0],16) for l in subprocess.check_output(['arm-none-eabi-nm',O+'/t.elf'],text=True).splitlines() if len(l.split())==3}
subprocess.check_call(['arm-none-eabi-objcopy','-O','binary',O+'/t.elf',O+'/t.bin']); img=open(O+'/t.bin','rb').read()
u=Uc(UC_ARCH_ARM,UC_MODE_THUMB|UC_MODE_MCLASS); u.mem_map(0x20000000,0x90000); u.mem_write(0x20000000,img); cs=Cs(CS_ARCH_ARM,CS_MODE_THUMB|CS_MODE_MCLASS); cost={}; cyc=[0,0,0]
def price(a,sz):
    m=next(cs.disasm(bytes(u.mem_read(a,sz)),a),None); n=m.mnemonic if m else ''
    if n.startswith(('ldrd','strd')): return 3
    if n.startswith(('ldm','stm','push','pop')): return 1+len(m.op_str.split('{')[1].split(','))
    if n.startswith('ldr'): return 2
    return 1
def step(uc,a,sz,_):
    if a not in cost: cost[a]=price(a,sz)
    cyc[0]+=cost[a]+(2 if cyc[1] and a!=cyc[1] else 0); cyc[1]=a+sz      # a taken branch refills the pipeline
u.hook_add(UC_HOOK_CODE,step); SP=0x2008f000
def call(f,*r):
    for i,x in enumerate(r): u.reg_write([UC_ARM_REG_R0,UC_ARM_REG_R1,UC_ARM_REG_R2,UC_ARM_REG_R3][i],x)
    u.reg_write(UC_ARM_REG_SP,SP); u.reg_write(UC_ARM_REG_LR,0x2008f801); cyc[0]=cyc[1]=0; u.emu_start(sym[f]|1,0x2008f800); return cyc[0]
def fold(x):
    v=0
    while x: v^=x&3; x>>=2
    return v
def reg(r,d): w=3<<30|r<<18|d; w|=(fold(w)^1)<<28; return call('vga_word',w)
call('vga_reset'); T=0x20087000; OUT=0x20089000
crt={3:(0x5f,0x4f,0x50,0x82,0x55,0x81,0xbf,0x1f,0,0x4f,0x0d,0x0e,0,0,0,0,0x9c,0x8e,0x8f,0x28,0x1f,0x96,0xb9,0xa3,0xff),0x12:(0x5f,0x4f,0x50,0x82,0x54,0x80,0x0b,0x3e,0,0x40,0,0,0,0,0,0,0xea,0x8c,0xdf,0x28,0,0xe7,4,0xe3,0xff),0x0d:(0x2d,0x27,0x28,0x90,0x2b,0x80,0xbf,0x1f,0,0xc0,0,0,0,0,0,0,0x9c,0x8e,0x8f,0x14,0,0x96,0xb9,0xe3,0xff),0x13:(0x5f,0x4f,0x50,0x82,0x54,0x80,0xbf,0x1f,0,0x41,0,0,0,0,0,0,0x9c,0x8e,0x8f,0x28,0x40,0x96,0xb9,0xa3,0xff)}
rnd=random.Random(1); pic=bytes(rnd.getrandbits(8) for _ in range(262144)); u.mem_write(sym['vga_mem'],pic)
import ctypes; subprocess.check_call(['gcc','-O2','-w','-shared','-fPIC',R+'/vga_core.c','-o',O+'/h.so']); H=ctypes.CDLL(O+'/h.so'); ctypes.memmove(ctypes.addressof((ctypes.c_uint32*65536).in_dll(H,'vga_mem')),pic,262144)
HT=(ctypes.c_uint32*16)(); HL=(ctypes.c_uint32*1024)(); H.vga_reset(); differ=0
def reg(r,d): w=3<<30|r<<18|d; w|=(fold(w)^1)<<28; H.vga_word(ctypes.c_uint32(w)); return call('vga_word',w)
for i in range(256): reg(256+i,rnd.getrandbits(18))
for name,m,misc,sr1,g5,g6,pan,limit in(('80-column text, every colour different',3,0x67,0,0x10,0x0e,8,31.78*150),('text, scrolled sideways',3,0x67,0,0x10,0x0e,3,31.78*150),('640 x 480, 16 colours',0x12,0xe3,1,0,5,0,31.75*150),('the same, scrolled sideways',0x12,0xe3,1,0,5,3,31.75*150),('320 x 200, 256 colours',0x13,0x63,1,0x40,5,0,31.75*150),('80-column text in 8-dot letters',3,0x63,1,0x10,0x0e,0,31.75*150),('320 x 200, 16 colours',0x0d,0x63,9,0,5,0,31.75*150)):
    for i,x in enumerate(crt[m]): reg(0x20+i,x)
    for i in range(16): reg(0x40+i,i)
    for r,d in((0x60,1),(0x55,1),(8,misc),(1,sr1),(0x15,g5),(0x16,g6),(0x50,0x0c if m==3 else 1),(0x52,15),(0x53,pan)): reg(r,d)
    H.vga_frame(HT); fr=call('vga_frame',T); L=[]; dots,rows=struct.unpack('<II',u.mem_read(T,8))
    for y in range(120):
        L.append(call('vga_line',T,y,OUT)); H.vga_line(HT,y,ctypes.byref(HL,128)); differ+=bytes(u.mem_read(OUT,dots*4))!=bytes(HL)[128:128+dots*4]
    w=max(L[70:]); print(f'{name}: {w} cycles a line of {limit:.0f} ({100*w/limit:.0f}%), {fr} for a new frame'); bad|=w>limit*.95 or fr>25*limit
print(f'{differ} of 840 lines differ from the C version that the simulation uses'); bad|=differ!=0
h=2<<30|15<<24|15<<16|0x1234; h|=(fold(h)^1)<<28; pk=[call('vga_word',h)]; x=0
for i in range(16): v=rnd.getrandbits(32); x^=v; pk.append(call('vga_word',v))
pk.append(call('vga_word',x)); g=3<<30|0x105<<18|0x2345; g|=(fold(g)^1)<<28; pk.append(call('vga_word',g)); er=struct.unpack('<I',u.mem_read(sym['vga_errors'],4))[0]
print(f'words from the card: {max(pk)} cycles for the longest, {sum(pk)/len(pk):.0f} on average; one arrives every {.36*150:.0f}; {er} errors'); bad|=sum(pk)/len(pk)>38 or er!=0       # the ring takes 8192 words, so the average counts
print('FAIL' if bad else 'PASS'); sys.exit(bad)
