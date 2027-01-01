# Worst and best delays at the pins of the two finished FPGAs, from nextpnr's delay file, and how far the 486's clock runs ahead of the CPU FPGA's.
#   pintimes.py cpu.sdf bridge.sdf [delays.vh]: prints them and writes the table full/sim/delays.v uses
#   pintimes.py --check cpu.sdf: is there enough time on the 486's side? full/build.sh asks after each placement
# nextpnr checks register to register only, so nothing else looks at these. Pads and clock tree are not in its file: pads from Project Trellis
# (LVCMOS33, speed grade 6: in 0.99-1.14, out 1.99-2.67, enable 2.20-3.02 ns), the tree from the data sheet's clock-to-output, 6.8 ns less pads and register.
import re,sys,collections,json
sys.setrecursionlimit(100000)
Q=r'^(q\w+|dbuf_to_cpu|sr_oe_n|pend)_TRELLIS'      # the registers the cycle is taken into. The quick write (fpga_cpu.v) looks at the same pins for longer, but at 40 MHz only, where there is a clock more
IN,OUT,EN,TREE,FAST,REG=(.99,1.14),(1.99,2.67),(2.20,3.02),(1.3,1.8),.5,(1.2,1.03)     # FAST: the quickest chip against nextpnr's slow figures, an assumption; REG: see out()
class T:
    def __init__(s,f):
        t=re.sub(r'\bpad\\?\[(\d+)\\?\]\\?\.p(?=[/$\\)])',r'ld[\1]$tr_io',open(f).read()); un=lambda x:x.replace('\\',''); s.E=collections.defaultdict(list); s.R=collections.defaultdict(list); s.su={}; s.io=set(); s.kind={}
        for a,b,mn,mx in re.findall(r'\(INTERCONNECT (\S+) (\S+) \((\d+):\d+:\d+\) \(\d+:\d+:(\d+)\)\)',t): s.E[un(a)].append((un(b),int(mn)/1000,int(mx)/1000))
        for blk in t.split('(CELL\n')[1:]:
            k=re.search(r'CELLTYPE "(\S+)"',blk)[1]; i=re.search(r'\(INSTANCE (\S*)\)',blk)
            if not i or k=='top': continue
            i=un(i[1]); s.kind[i]=k
            if k=='TRELLIS_IO': s.io.add(i)
            for p,q,mn,mx in re.findall(r'\(IOPATH (\S+) (\S+) \((\d+):\d+:\d+\) \(\d+:\d+:(\d+)\)\)',blk): s.E[i+'/'+p].append((i+'/'+q,int(mn)/1000,int(mx)/1000))
            for p,c,mx in re.findall(r'\(SETUPHOLD \(posedge (\S+)\) \(\w+ (\S+)\) \(-?\d+:\S+?\) \(\S+?:(\d+)\)\)',blk): s.su[i+'/'+p]=int(mx)/1000
        for a in s.E:
            for b,mn,mx in s.E[a]: s.R[b].append((a,mn,mx))
        s.memo={}
    def arr(s,p):
        """earliest and latest arrival at a pin, from each source: 'clk' or an input pad"""
        if p in s.memo: return s.memo[p]
        s.memo[p]={}; o={}
        for a,mn,mx in s.R[p]:
            c,q=a.rsplit('/',1)
            src={'clk':(0,0)} if q in('CLK','CLKA','CLKB','WCK') else {'pad '+c[:-6]:(0,0)} if c in s.io and q=='O' else s.arr(a)
            for k,(l,u) in src.items(): x=o.get(k,(9e9,-9e9)); o[k]=(min(x[0],l+mn),max(x[1],u+mx))
        s.memo[p]=o; return o
    def walk(s,a,b):
        """delay from one pin to another, forwards"""
        best=[]
        def go(p,l,u,d):
            if p==b: best.append((l,u)); return
            if d<14:
                for q,mn,mx in s.E[p]: go(q,l+mn,u+mx,d+1)
        go(a,0,0,0); return (min(x[0] for x in best),max(x[1] for x in best)) if best else None
    def out(s,name,pin='I',src='clk'):
        # a register in the pad itself is not in nextpnr's file: Project Trellis's figures for it, clock to IOLDO and to IOLTO
        v=[(REG[pin=='T'],)*2 if c+'$IOL' in s.kind else s.arr(c+'/'+pin).get(src) for c in s.io if re.fullmatch(name,c[:-6])]; v=[x for x in v if x]
        return min(x[0] for x in v)+(OUT if pin=='I' else EN)[0],max(x[1] for x in v)+(OUT if pin=='I' else EN)[1]
    def inp(s,name,where=None):
        """pad to register, setup included; an IO cell's own register counts as setup .44"""
        l,u,w=9e9,0,''
        for p,su in s.su.items():
            if where and not re.search(where,p): continue
            for k,(a,b) in s.arr(p).items():
                if k[:4]=='pad ' and re.fullmatch(name,k[4:]): l=min(l,a); u,w=max((u,w),(b+su,p))
        return l+IN[0],u+IN[1],w
def lead(c):
    """486 clock edge at its pin to the same edge at the FPGA's registers, per jumper setting: (fast chip, slow chip)"""
    r={}; txt=open(__file__.replace('tools/pintimes.py','full/rtl/clocks.v')).read()
    ph=[[int(eval(x)) for x in re.search(rf'EHXPLLL #\(`PLL_FIXED, ([^\n]*?)\)\n\s+{u}\b',txt)[1].replace('.CLKOS_CPHASE(','').replace('.CLKOS2_CPHASE(','').replace('.CLKOS3_CPHASE(','').replace(')','').split(',')] for u in('u_a','u_b')]
    fb=[c.walk(f'u_clk.{u}/CLKOP',f'u_clk.{u}/CLKFB') or (0,0) for u in('u_a','u_b')]
    for i,(o,n,div) in enumerate((('CLKOS','25',32),('CLKOS2','33',24),('CLKOS3','40',20))):
        a=c.walk(f'u_clk.u_a/{o}','u_clk.u_d/CLKI'); b=c.walk(f'u_clk.u_b/{o}','cpu_clk$tr_io/I'); d=(ph[1][i]-ph[0][i])%div; d=(d-div if d>div/2 else d)*1.25
        slow=a[1]-fb[0][1]+TREE[1]-(b[1]-fb[1][1]+OUT[1]+2.0)-d; fast=FAST*(a[0]-fb[0][0]+TREE[0]-(b[0]-fb[1][0]+OUT[0]))-1.2-d; r[n]=(fast,slow)
    return r
def check(c):
    """The limits the bench with delays was passed with (full/sim/timing.sh), worst case, ns: 486 outputs 14, buffer and track 6 (address 4.5 and what the ringing takes), 486 input setup 5."""
    L=lead(c); bad=[]; lo={k:min(v) for k,v in L.items()}; hi={k:max(v) for k,v in L.items()}; p=lambda n,w=None: c.inp(n,w)[1]
    la=json.load(open(__file__.replace('pintimes.py','si/la_u1.json'))); adr,ad4=[max(14+4.5+t+p(rf'la\[{n[2:]}\]',w) for n,t in la.items()) for w in(Q,None)]       # 486, buffer, the line as it settles at the FPGA (si.py ring), pin to register: line by line
    rise=max((c.walk(k+'/CLK','sr_we_n$tr_io/I') or (0,0))[1] for k in c.kind if k.startswith('we_n_TRELLIS_FF'))+OUT[1]
    def need(what,have): print(f'  {what:50} {have:5.1f} ns over'); NEED.append(have); bad.append(what) if have<1 else None      # 1 ns to spare: the clock tree is an estimate
    for k,T_ in(('33',30),('40',25)):
        l=L[k][1]                                             # the slow chip's own lead
        if k=='33': need('33 MHz: ADS# at the end of T1',T_+l-20-p('cpu_ads_n')); need('33 MHz: address at the end of T1',T_+l-adr); need('33 MHz: W/R#, M/IO#, D/C#, A31 at the end of T1',T_+l-20-p('cpu_(wr|dc|mio|a31|lock_n)',Q)); need('33 MHz: byte enables at the end of T1',T_+l-14-8.1-p(r'lbe_n\[\d\]'))
        if k=='33':                                           # the bench pairs the slowest track with the slowest pin; a placement must pass there too
            w=T_+l-14-13.5-p(r'la\[\d+\]',Q); print(f'  33 MHz: address as the bench pairs it              {w:5.1f} ns over'); bad.append('bench') if w<.05 else None
        else: need('40 MHz: ADS# at the end of T1',T_+l-20-p('cpu_ads_n','^ads_q')); need('40 MHz: address half a clock later',1.5*T_+l-ad4); need('40 MHz: W/R#, M/IO#, A31 a clock later',2*T_+l-20-p('cpu_(wr|mio|a31)')); need('40 MHz: W/R# for the data buffers, half a clock later',1.5*T_+l-20-p('cpu_wr','^db_on'))
        need(k+' MHz: BLAST# after a burst word',(T_ if k=='33' else 2*T_)+l-20-p('cpu_blast_n')); need(k+' MHz: write ends before the address moves',T_/2+5.5-l-rise-7.9)
        need(k+' MHz: BRDY#, KEN#, BOFF# at the 486',T_-l-c.out('cpu_(boff_n|brdy_n|ken_n|eads_n)')[1]-1.3-5)
    need('40 MHz: write data at the SRAM before WE# ends',25+rise+7.9-6-c.out('dbuf_oe_n')[1]-1.3-6.6-9.5)      # from the middle of T1's second clock: buffers on, track; the SRAM wants the data 6 ns early
    need('33 MHz: a word of the line cache in one clock',30-L['33'][1]-max(c.out(r'ld\[\d+\]')[1],c.out(r'ld\[\d+\]','T')[1])-7.2-4.5-5)      # pad, track as it settles at the 486's buffers, buffer, setup
    for k in L: need(k+' MHz: the 486 keeps its signals long enough',3+2+c.inp('cpu_(ads_n|blast_n|lock_n|wr|dc|mio|a31)')[0]*FAST-hi[k]); need(k+' MHz: and so does the FPGA',lo[k]+c.out('cpu_(boff_n|brdy_n|ken_n|eads_n)')[0]*FAST+.6-3)
    print(f'RESERVE {round(100*min(NEED))}')
    return not bad
NEED=[]
if __name__=='__main__':
    if sys.argv[1]=='--check': c=T(sys.argv[2]); print('486 clock ahead of the FPGA by',', '.join(f'{k} MHz {min(v):.1f}-{max(v):.1f} ns' for k,v in lead(c).items())); sys.exit(0 if check(c) else 1)
    c,b=T(sys.argv[1]),T(sys.argv[2]); L=lead(c); o=[]
    print('486 clock ahead of the FPGA by',', '.join(f'{k} MHz: {v[0]:.1f} (fast chip) to {v[1]:.1f} ns (slow)' for k,v in L.items()))
    for i,k in enumerate(('25','33','40')): print(f'LEAD {i} 0 {L[k][1]:.2f}\nLEAD {i} 1 {L[k][0]:.2f}')
    def put(n,v,one=False): lo,hi=(v[1],v[1]) if one else v[:2]; o.append(f'`define {n} {lo:.2f}, {hi:.2f}, {lo*FAST:.2f}, {hi*FAST:.2f}'); print(f'  {n:7} {v[0]:5.1f} to {v[1]:5.1f} ns',v[2] if len(v)>2 else '')
    for n,p in dict(D_RST='cpu_reset',D_ATC='abuf_to_cpu',D_DB='dbuf_oe_n',D_DTC='dbuf_to_cpu',D_SOE='sr_oe_n').items(): put(n,c.out(p),True)
    p=lambda x,q: (lambda v: v[1]+OUT[1])(max((c.walk(k+'/CLK','sr_we_n$tr_io/I') or (0,0)) for k in c.kind if re.match(x+'_TRELLIS_FF',k))); dn,up=p('we_p',0),p('we_n',0)
    print(f'  WE#: falls {dn:.1f} ns after the clock, rises {up:.1f} ns after its middle'); o+=[f'`define D_WUP {up:.2f}, {up*FAST:.2f}',f'`define D_WDN {dn:.2f}, {dn*FAST:.2f}']
    put('D_CTL',c.out('cpu_(boff_n|brdy_n|ken_n|eads_n|a20m_n|intr|nmi)'))
    for n,p in dict(D_LA=r'la\[\d+\]',D_LBE=r'lbe_n\[\d\]',D_LD=r'ld\[\d+\]').items(): x,y=c.out(p),c.out(p,'T'); put(n,(min(x[0],y[0]),max(x[1],y[1])))
    for n,p in dict(I_WR='cpu_wr',I_CTL='cpu_(dc|mio|a31)',I_LA=r'la\[\d+\]').items(): put(n,c.inp(p,Q))
    put('I_AD40',c.inp('cpu_ads_n','^ads_q'))                 # the only one that counts at 40 MHz
    for n,p in dict(I_ADS='cpu_ads_n',I_WR40='cpu_wr',I_CTL40='cpu_(dc|mio|a31)',I_LA40=r'la\[\d+\]',I_LCK='cpu_lock_n',I_BLA='cpu_blast_n',I_LBE=r'lbe_n\[\d\]',I_LD=r'ld\[\d+\]',I_LK2=r'lk_in\[\d\]').items(): put(n,c.inp(p))
    put('D_LK1',c.out(r'lk_out\[\d\]')); put('D_LK2',b.out(r'lk_out\[\d\]')); put('I_LK1',b.inp(r'lk_in\[\d\]'))
    put('D_VSEL',c.out('v_sel')); put('I_VOK',c.inp('v_ok')); x,y=b.out(r'zx\[\d+\]'),b.out(r'zx\[\d+\]','T'); put('D_BX',(min(x[0],y[0]),max(x[1],y[1]))); put('I_BX',b.inp(r'zx\[\d+\]|zc\[\d\]|zs|zrst|zbusy'))
    x,y=b.out(r'isa_ad\[\d+\]'),b.out(r'isa_ad\[\d+\]','T'); put('D_IAD',(min(x[0],y[0]),max(x[1],y[1]))); put('D_IC',b.out('isa_(dbuf_oe_n|dbuf_dir|le_hi|le_lo)')); put('I_IAD',b.inp(r'isa_ad\[\d+\]'))
    if len(sys.argv)>3: open(sys.argv[3],'w').write('// Written by tools/pintimes.py from the place and route of these images. Slow corner: first change, settled; fast corner: the same.\n'+'\n'.join(o)+'\n')
