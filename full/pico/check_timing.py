# Two checks of the Pico firmware without a Pico. Needs unicorn, capstone, arm-none-eabi-gcc.
#  1. the two programs in link.pio against the FPGA's wires, with any phase between the clocks, clock error and skew.
#  2. processor cycles for each kind of scan line and each control byte, from the compiled code: every instruction is run in
#     an emulator and priced by the Cortex-M4's timing table (Arm prints none for the M33, a similar machine).
import os,random,struct,subprocess,sys
R=os.path.dirname(os.path.abspath(__file__)); bad=0
def link(mhz,skew,ppm,seed):
    # a byte every 20 ns at the most; its strobe turns over with it. The state machine: WAIT, then IN one clock later
    rnd=random.Random(seed); by=[rnd.getrandbits(8) for _ in range(200)]; t=100+rnd.random()*40; ev=[]; k=0; T=20*(1+ppm*1e-6)
    for b in by: k^=1; ev+=[(t+skew,'d',b),(t,'c',k)]; t+=T*rnd.choice((1,1,1,1,2,3))
    ev.sort(key=lambda e:e[0]); p=1000/mhz; now=0; i=0; c=d=0; s1=s2=(0,0); pc=0; got=[]
    while now<t+200:
        while i<len(ev) and ev[i][0]<=now:
            if ev[i][1]=='c': c=ev[i][2]
            else: d=ev[i][2]
            i+=1
        s2,s1=s1,(c,d)                                   # two flip-flops on every input
        if pc in(0,2):
            if s2[0]==(1 if pc==0 else 0): pc+=1
        else: got.append(s2[1]); pc=(pc+1)%4
        now+=p
    return got==by
for mhz in(150,):
    ok=[s for s in [x/2 for x in range(-40,41)] if all(link(mhz,s,ppm,k) for k in range(40) for ppm in(-100,100))]
    print(f'link at {mhz} MHz: right with data from {-min(ok)} ns early to {max(ok)} ns late against the strobe' if ok else 'link fails'); bad|=not ok or min(ok)>-3 or max(ok)<3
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
call('vga_reset'); T=0x20087000; OUT=0x20088000; SRC=sym['vga_fb']
rnd=random.Random(1); pic=bytes(rnd.getrandbits(8) for _ in range(2048)); u.mem_write(SRC,pic)
import ctypes; subprocess.check_call(['gcc','-O2','-w','-shared','-fPIC',R+'/vga_core.c','-o',O+'/h.so']); H=ctypes.CDLL(O+'/h.so'); H.vga_reset()
HT=(ctypes.c_uint32*16)(); HL=(ctypes.c_uint32*1024)(); worst=0; total=n=0
def ctl(*b):
    global worst,total,n; q=0
    for x in b: H.vga_ctl(x); q+=call('vga_ctl',x)
    worst=max(worst,q); total+=q; n+=len(b)
for i in range(256): ctl(0xA3,i,rnd.getrandbits(6),rnd.getrandbits(6),rnd.getrandbits(6))
for name,w,h,k,limit in(('720 dots, text',720,400,0,31.78*150),('640 x 480, 16 colours',640,480,0,31.75*150),('320 dots shown twice, 256 colours',320,400,0x20,31.75*150),('VESA 640 x 480, 65536 colours',640,480,0x48,31.75*150),('VESA 640 x 480, 32768 colours',640,480,0x44,31.75*150),('VESA 320 x 200, 65536 colours',320,200,0x48,31.75*150),('VESA 800 x 600, 256 colours (at 200 MHz)',800,600,0x40,26.4*200)):
    ctl(0xA2,w//4,h&255,k|h>>8); H.vga_frame(HT); fr=call('vga_frame',T); dots=struct.unpack('<I',u.mem_read(T,4))[0]; u.mem_write(OUT,bytes(3200)); ctypes.memset(HL,0,3200)
    c=call('vga_line',T,SRC,OUT); H.vga_line(HT,pic,HL); sz=dots*(2 if k&0xc else 4); same=bytes(u.mem_read(OUT,sz))==bytes(HL)[:sz]
    print(f'{name}: {c} cycles a line of {limit:.0f} ({100*c/limit:.0f}%), {fr} for a new frame'+('' if same else ' - NOT the same dots as the C version of the simulation')); bad|=c>limit*.95 or not same
er=struct.unpack('<I',u.mem_read(sym['vga_errors'],4))[0]
print(f'control bytes: {total/n:.0f} cycles each; at their densest, one colour after the other, they come every {20*.15:.0f}, into a ring of 1024; {er} errors'); bad|=er!=0
print('FAIL' if bad else 'PASS'); sys.exit(bad)
