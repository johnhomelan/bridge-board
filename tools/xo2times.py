# Delays at the pins of the Zorro and video FPGA images (nextpnr's delay files) as a table for the bench with delays: xo2times.py zorro.sdf video.sdf out.vh
# Pads and clock tree are not in those files. From the MachXO2 data sheet for the -6 grade: clock to output about 7 ns through the clock tree, 5.2 with the PLL, split here
# into pad out 3.0, pad in 1.2, register .4 and tree; the video FPGA's PLL takes the tree away. The fastest chip is taken as twice as fast.
import sys; sys.setrecursionlimit(100000); import os
HERE=os.path.dirname(os.path.abspath(__file__)); _a=sys.argv; S=open(HERE+'/pintimes.py').read(); exec(S[:S.index('def lead(c):')]); IN,OUT,EN,FAST=(1.0,1.2),(2.5,3.0),(2.6,3.4),.5
z,v=T(_a[1]),T(_a[2]); o=[]
def put(n,x): lo,hi=x[:2]; o.append(f'`define {n} {lo:.2f}, {hi:.2f}, {lo*FAST:.2f}, {hi*FAST:.2f}'); print(f'  {n:7} {lo:5.1f} to {hi:5.1f} ns',x[2] if len(x)>2 else '')
def both(t,n,only=None):
    q=[]
    for pin,e in(('I',OUT),('T',EN)):
        for c in t.io:
            if re.fullmatch(n,c[:-6]):
                for k,(a,b) in t.arr(c+'/'+pin).items():
                    if not only or re.match(only,k): q.append((a+e[0],b+e[1]))
    return min(a for a,_ in q),max(b for _,b in q)
print('video FPGA')
for n,p in dict(DV_LD=r'ld\[\d+\]',DV_OK='v_ok',DV_A=r's_a\[\d+\]|s_be_n\[\d\]',DV_D=r's_d\[\d+\]',DV_OE='s_oe_n',DV_WE='s_we_n').items(): put(n,both(v,p,'clk') if n!='DV_WE' else both(v,p))
for n,p in dict(IV_LA=r'la\[\d+\]|h_mio|h_wr|lbe_n\[\d\]',IV_LD=r'ld\[\d+\]',IV_SEL='v_sel',IV_D=r's_d\[\d+\]').items(): put(n,v.inp(p))
print('Zorro FPGA')
for n,p in dict(DZ_X=r'zx\[\d+\]|zc\[\d\]|zs|busy|zrst',DZ_BUS=r'z_am\[\d+\]|z_d\[\d+\]').items(): put(n,both(z,p,'clk'))
for n,p in dict(DZ_SL='z_slave_n|z_cfgout_n|z_cinh_n|z_dtack_n',DZ_OE='am_oe_n|d_oe_n|am_out|d_out').items(): x=both(z,p,'pad'); put(n,(x[1]+IN[1],x[1]+IN[1]))
for n,p in dict(IZ_X=r'zx\[\d+\]',IZ_BUS=r'z_(am|d|al)\[\d+\]|z_fc\[\d\]|z_read',IZ_CTL=r'z_(rst|as|uds|lds|ds1|ds0)_n').items(): x=z.inp(p); put(n,(x[1],x[1]) if n=='IZ_CTL' else x)       # strobes come at any moment: one clean edge
o+=['`define V_TREE 3.60, 3.60, 1.80, 1.80','`define Z_TREE 3.60, 3.60, 1.80, 1.80','`define Z_SKEW 0.80, 0.80, 0.40, 0.40','`define DZ_PAD 3.00, 3.00, 1.50, 1.50']
def late(pin,src): return z.arr('z_slave_n$tr_io/I').get(src,(0,0))[1]
hit=max((z.walk(k+'/CLK','z_slave_n$tr_io/I') or (0,0))[1] for k in z.kind if k.startswith('hit3'))
f3=5+3.6+hit+OUT[1]+5; as2=5+IN[1]+late('I','pad z_as_n')+OUT[1]+5; print(f'/SLAVE after /FCS {f3:.1f} ns (Zorro III allows 25), after /AS {as2:.1f} ns (Zorro II allows 35)')
open(_a[3],'w').write('// Written by tools/xo2times.py. Slow corner: first change, settled; fast corner: the same.\n'+'\n'.join(o)+'\n')
