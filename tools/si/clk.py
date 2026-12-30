# The 486's clock from its FPGA pin through two resistors to the 486 and to the video FPGA, as one circuit in ngspice: ringing, and how far apart the two edges are.
# The same for the 50 MHz clock behind its buffer. clk.py [board]
import sys,os,math; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import si
B=si.Board(sys.argv[1] if len(sys.argv)>1 else si.ROOT+'/full/kicad/bridgeboard486.kicad_pcb')
length=lambda n: sum(math.dist(t[1:3],t[3:5]) for t in B.tr[n])
print('tracks, mm:',{n:round(length(n)) for n in('CPU_CLK','P_CLK','H_CLK','CLK50_R','CK_C','CK_B','CK_Z','CK_V','CLK50_C','CLK50_B','CLK50_Z','CLK50_V') if n in B.tr})
def edge(rows,k,up,t0):
    lv=1.5; w=[(r[0],r[k]) for r in rows if t0<=r[0]<t0+si.HALF-1e-10]; return next(((t-t0)*1e9 for t,v in w if (v>=lv)==up),None)
def rep(name,rows,rx,tr):
    for i,p in enumerate(rx):
        s,ov,un,bk=si.judge(rows,i+1,tr); print(f'  {name:7} {p:8} rises {edge(rows,i+1,True,si.T0):.2f} ns, falls {edge(rows,i+1,False,si.T0+si.HALF):.2f}; above 3.3 V by {ov:.2f}, below ground by {un:.2f}, dips back {bk:.2f} V')
for st in('strong','normal','weak'):
    R,tr=si.STR['fpga'][st]; o=[]; a,N=si.circuit(B,'CPU_CLK','c',None,o,[]); b,M=si.circuit(B,'P_CLK','p',None,o,[]); c,Q=si.circuit(B,'H_CLK','h',None,o,[])
    si.pulse(o,'drv',N(a['U1.108']),R,tr); o+=[f"Rs1 {N(a['R35.1'])} {M(b['R35.2'])} 33",f"Rs2 {N(a['R118.1'])} {Q(c['R118.2'])} 33"]
    rep(st,si.spice(o,[M(b['U5.C3']),Q(c['U41.49'])]),['486','video'],tr)
