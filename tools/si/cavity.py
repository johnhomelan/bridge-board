# What the missing return path costs. si.py takes unbroken copper under every track; here the supply layer (In4) is what it is: four areas, each a sheet over the ground layer
# (In1) with the board's decoupling capacitors between them. Where a track changes layers or crosses a gap its return current is pushed into that sandwich, and every other track that
# changes layers or crosses a gap nearby picks the voltage up. A whole bus switches at once, all lines the same way. Sheets: 0.5 mm grid, trapezoidal rule. cavity.py [board] [-weak]
import os,sys,re,math,collections,heapq; import numpy as np, pcbnew as P
from scipy.sparse import coo_matrix; from scipy.sparse.linalg import splu
from shapely.geometry import Point; import shapely
HERE=os.path.dirname(os.path.abspath(__file__)); sys.path[:0]=[HERE,os.path.dirname(HERE)]; import si,necks
PATH=next((a for a in sys.argv[1:] if a[0]!='-'),si.ROOT+'/full/kicad/bridgeboard486.kicad_pcb')
ZN=('+3V3','+5V','VCPU','+1V1'); SH={'F':0.,'In2':.38,'In3':.62,'B':1.}   # how much of a layer's return current the supply layer carries, from the distances to In1 and In4
D=1.12e-3; ER=4.3; G=.5; X0,Y0,X1,Y1=50.3,29,344.5,125.; NX=int((X1-X0)/G); NY=int((Y1-Y0)/G); CC=8.854e-12*ER*(G*1e-3)**2/D; LL=4e-7*math.pi*D; H=50e-12; NT=240
b=P.LoadBoard(PATH); mm=P.ToMM; B=si.Board(PATH)
A={n:necks.area(b,n).buffer(.36).buffer(-.36) for n in ZN}; xs=X0+G*(np.arange(NX)+.5); ys=Y0+G*(np.arange(NY)+.5); dom=-np.ones((NX,NY),int); mx,my=np.meshgrid(xs,ys,indexing='ij')
for i,n in enumerate(ZN): dom[shapely.contains_xy(A[n].buffer(.14),mx,my)]=i
from scipy.ndimage import label
for i,n in enumerate(ZN):                                    # crumbs of the grid that hang on nothing
    q,k=label(dom==i,np.ones((3,3))); big=np.argmax(np.bincount(q.ravel())[1:])+1; w=(dom==i)&(q!=big); dom[w]=-1
    if w.sum(): print(n,'cells left out',w.sum(),'of',(q>0).sum())
idx=-np.ones((NX,NY),int); idx[dom>=0]=np.arange((dom>=0).sum()); N=(dom>=0).sum(); pts=np.argwhere(dom>=0); of=dom[dom>=0]
def node(d,x,y):                                             # nearest cell of area d
    q=np.where(of==d)[0]; k=np.argmin((xs[pts[q,0]]-x)**2+(ys[pts[q,1]]-y)**2); return q[k]
br=[]; cp=[]                                                  # (a,b or -1,R,L,C); cp: pairs of branches that lie over each other
# the ground copper on the back is a second sheet, 0.12 mm under the supplies, held to In1 by its holes. Nodes N.. belong to it.
DB=.12e-3; pour=np.zeros((NX,NY),bool); Zp=necks.area(b,'GND',P.B_Cu); pour=shapely.contains_xy(Zp,mx,my); pidx=-np.ones((NX,NY),int); pidx[pour]=N+np.arange(pour.sum()); M=N+pour.sum(); ppts=np.argwhere(pour)
for i,j in pts:
    for u,v in((i+1,j),(i,j+1)):
        if u<NX and v<NY and dom[u,v]==dom[i,j]:
            if pour[i,j] and pour[u,v]: cp.append((idx[i,j],idx[u,v],pidx[i,j],pidx[u,v]))
            else: br.append((idx[i,j],idx[u,v],1.2e-3,LL,None))
    for u,v,o in((i+1,j+1,((i+1,j),(i,j+1))),(i+1,j-1,((i+1,j),(i,j-1)))):       # a neck that runs across the grid
        if u<NX and 0<=v<NY and dom[u,v]==dom[i,j] and all(p[1]<0 or p[1]>=NY or dom[p]!=dom[i,j] for p in o): br.append((idx[i,j],idx[u,v],2e-3,1.5*LL,None))
for i,j in ppts:
    for u,v in((i+1,j),(i,j+1)):
        if u<NX and v<NY and pour[u,v] and not (dom[i,j]>=0 and dom[u,v]==dom[i,j]): br.append((pidx[i,j],pidx[u,v],1.2e-3,LL*(D+DB)/D,None))
ptree=__import__('scipy.spatial',fromlist=['cKDTree']).cKDTree(np.c_[xs[ppts[:,0]],ys[ppts[:,1]]])
for x,y in B.via['GND']:
    d,k=ptree.query((x,y))
    if d<.6: br.append((N+k,-1,2e-3,.9e-9,None))
for f in b.GetFootprints():
    for q in f.Pads():
        if q.GetNetname()=='GND' and q.HasHole():
            d,k=ptree.query((mm(q.GetPosition().x),mm(q.GetPosition().y)))
            if d<2.5: br.append((N+k,-1,2e-3,1.2e-9,None))
def farad(t): m=re.match(r'([\d.]+)\s*([munp])',t); return float(m[1])*dict(m=1e-3,u=1e-6,n=1e-9,p=1e-12)[m[2]] if m else None
nc=0
for f in b.GetFootprints():
    p={q.GetNetname():q.GetPosition() for q in f.Pads()}
    if f.GetReference()[0]=='C' and 'GND' in p and len(p)==2:
        n=next(k for k in p if k!='GND'); C=farad(f.GetValue())
        if n in ZN and C: a=node(ZN.index(n),mm(p[n].x),mm(p[n].y)); br.append((a,-1,.02 if C<5e-6 else .01,1.5e-9 if f.IsFlipped() else 1.7e-9,C)); nc+=1   # part 0.7 nH, its holes and pads the rest
cp=np.array(cp).reshape(-1,4); Lm=np.array([[LL,LL],[LL,LL*(D+DB)/D]]); Yc=np.linalg.inv(2*Lm/H+1.2e-3*np.eye(2)); Zh=2*Lm/H-1.2e-3*np.eye(2)
over=np.argwhere(pour&(dom>=0)); co_a=idx[over[:,0],over[:,1]]; co_b=pidx[over[:,0],over[:,1]]; CO=8.854e-12*ER*(G*1e-3)**2/DB
for q in os.environ.get('ADD','').split():                 # a trial: ADD="+5V:204.5:68 ..." puts 100 nF there
    n,x,y=q.split(':'); br.append((node(ZN.index(n),float(x),float(y)),-1,.02,1.5e-9,1e-7)); nc+=1
def factor():
    r,c,v=[],[],[]; Gb=[]
    def two(a,z,g):
        for i,j,x in((a,a,g),(z,z,g),(a,z,-g),(z,a,-g)):
            if i>=0 and j>=0: r.append(i);c.append(j);v.append(x)
    for a,z,R,L,C in br: g=1/(R+2*L/H+(H/2/C if C else 0)); Gb.append(g); two(a,z,g)
    for q in cp:
        for i in(0,1):
            for j in(0,1):
                g=Yc[i,j]; p,u=q[2*i],q[2*i+1]; e,w=q[2*j],q[2*j+1]; r.extend((p,u,p,u)); c.extend((e,w,w,e)); v.extend((g,g,-g,-g))
    for a,z in zip(co_a,co_b): two(a,z,2*CO/H)
    r+=range(M); c+=range(M); v+=[2*CC/H if k<N else .02*CC/H for k in range(M)]; return splu(coo_matrix((v,(r,c)),shape=(M,M)).tocsc()),np.array(Gb)
LU,GB=factor(); a_=np.array([q[0] for q in br]); z_=np.array([q[1] for q in br]); R_=np.array([q[2] for q in br]); L_=np.array([q[3] for q in br]); Ci=np.array([1/q[4] if q[4] else 0 for q in br]); zz=np.where(z_<0,M,z_); C0=np.where(np.arange(M)<N,CC,.01*CC)
def run(J):                                                  # J: {cell: current over time}; returns the voltage of each cell over time
    V=np.zeros(M+1); I=np.zeros(len(br)); VC=np.zeros(len(br)); IC=np.zeros(M); Ip=np.zeros((2,len(cp))); IO=np.zeros(len(co_a)); out=np.zeros((NT,N),np.float32); W=np.zeros((NT,M)); m=z_>=0
    dv=lambda V: np.array([V[cp[:,0]]-V[cp[:,1]],V[cp[:,2]]-V[cp[:,3]]])
    for k,w in J.items(): W[:,k]+=w
    for t in range(NT):
        h=GB*(V[a_]-V[zz]+(2*L_/H-R_)*I-2*VC-H/2*Ci*I); hp=Yc@(dv(V)+Zh@Ip); ho=2*CO/H*(V[co_a]-V[co_b])+IO; rhs=W[t]+2*C0/H*V[:M]+IC
        f=lambda n,x: np.bincount(n,x,M); rhs+=f(z_[m],h[m])-f(a_,h)+f(cp[:,1],hp[0])-f(cp[:,0],hp[0])+f(cp[:,3],hp[1])-f(cp[:,2],hp[1])+f(co_a,ho)-f(co_b,ho)
        n=np.append(LU.solve(rhs),0); In=GB*(n[a_]-n[zz])+h; VC+=H/2*Ci*(I+In); I=In; Ip=Yc@dv(n)+hp; IO=2*CO/H*(n[co_a]-n[co_b])-ho; IC=2*C0/H*(n[:M]-V[:M])-IC; V=n; out[t]=n[:N]
    return out
def where(x,y):
    p=Point(x,y); return next((i for i,n in enumerate(ZN) if A[n].contains(p)),None)
def near(x,y): return min(range(4),key=lambda i:A[ZN[i]].distance(Point(x,y)))
def events(net,drv,paths=False):
    """walks the net away from its driver: [(cell, weight, distance mm, longest way on from there)]"""
    pc,vi,pins=si.graph(B,net)
    if drv not in pins: return []
    adj=collections.defaultdict(list)
    for l,p,q,a,c in pc: L=math.dist(p,q); adj[a].append((c,L,l,p,q)); adj[c].append((a,L,l,q,p))
    lay={}
    for v,(x,y) in zip(vi,B.via[net]):
        for i,k in enumerate(si.LN.values()): lay[v[i]]=(k,x,y)
        for i in range(4):
            for j in range(4):
                if v[i]!=v[j]: adj[v[i]].append((v[j],.5,'via',(x,y),(x,y)))
    s=pins[drv]; dist={s:0}; par={}; q=[(0,s)]; order=[]
    while q:
        d,n=heapq.heappop(q)
        if d>dist[n]: continue
        order.append(n)
        for o,L,l,p,r in adj[n]:
            if d+L<dist.get(o,1e9)-1e-9: dist[o]=d+L; par[o]=(n,l,p,r); heapq.heappush(q,(d+L,o))
    far={n:0 for n in dist}; use=set()
    for k,n in pins.items():
        if k!=drv and n in dist:
            m=n
            while m not in use or True:
                use.add(m)
                if m not in par: break
                far[m]=max(far[m],dist[n]-dist[m]); m=par[m][0]
    ev=[]; own=[]; layer_of={}
    for n in order:
        if n in par and n in use:
            m,l,p,r=par[n]
            if l!='via': layer_of[n]=l; layer_of.setdefault(m,l)
    for n in order:
        if n not in par or n not in use: continue
        m,l,p,r=par[n]
        if l=='via':
            a,c=layer_of.get(m),layer_of.get(n)
            if a and c and a!=c:
                d=where(*p); d=near(*p) if d is None else d; ev.append((node(d,*p),SH[c]-SH[a],dist[n],far[n])); own.append(n)
        elif SH[l]:
            k=max(2,int(math.dist(p,r)/.1)); last=None
            for i in range(k+1):
                x,y=p[0]+(r[0]-p[0])*i/k,p[1]+(r[1]-p[1])*i/k; d=where(x,y)
                if d is not None:
                    if last is not None and d!=last[0]: ev+=[(node(last[0],last[1],last[2]),-SH[l],dist[n],far[n]),(node(d,x,y),SH[l],dist[n],far[n])]; own+=[n,n]
                    last=(d,x,y)
    at={f'{r}.{q}':((x[0]+x[2])/2,(x[1]+x[3])/2) for r,q,x,_ in B.pad[net]}   # a track that starts or ends on a contact of the back, or on a pin that goes through: its return starts or ends there too
    for k,n in pins.items():
        if n in layer_of and n in dist and SH[layer_of[n]]: x,y=at[k]; y=min(y,124.); d=where(x,y); d=near(x,y) if d is None else d; ev.append((node(d,x,y),SH[layer_of[n]]*(1 if k==drv else -1),dist[n],far[n])); own.append(n)
    if not paths: return ev
    out={}
    for k,n in pins.items():
        if k!=drv and n in dist and k[0]!='R':
            way={n}
            while n in par: n=par[n][0]; way.add(n)
            out[k]=[(e,dist[pins[k]]-e[2]) for e,o in zip(ev,own) if o in way]
    return out
def ramp(t,tr): return np.clip(t/tr,0,1)
TT=(np.arange(NT)+1)*H; TD=7e-12
WEAK='-weak' in sys.argv                                      # slow chips: the corner in which the timing is tight
TR,RS=(2.2e-9,38) if WEAK else (1.2e-9,20)
def drive(jobs,tr=TR,Rs=RS,Z=55,add=None):
    J=add if add is not None else collections.defaultdict(lambda:np.zeros(NT))
    for net,drv in jobs:
        for c,w,d,far in events(net,drv): i=3.3/(Rs+Z); t=TT-1e-9-d*TD; J[c]=J[c]+w*i*(ramp(t,tr)-ramp(t-2*(far*TD+.35e-9),tr))
    return J
def pick(V,net,drv,late=False):                                         # voltage added on the way from the driver to each chip that listens, each piece as late as the rest of the way takes; the worst of them
    w=0.; L=0.
    for k,e in events(net,drv,True).items() if drv else ():
        t=np.zeros(NT)
        for (c,g,_,_),rest in e: d=int(rest*TD/H); t[d:]+=g*V[:NT-d,c]
        w=max(w,abs(t).max()); arrive=1e-9+TR+max((q[2]*TD+rest*TD for q,rest in e),default=0); u=np.where(abs(t)>.8)[0]; L=max(L,(TT[u[-1]]-arrive)*1e9 if len(u) else 0.)   # late: how long after its own edge a line is still more than 0.8 V off, which a level needs to be misread
    return (w,L) if late else w
def driver(net,*refs):
    us={r:f'{r}.{q}' for r,q,_,_ in B.pad[net]}; return next((us[r] for r in refs if r in us),None)
if __name__=='__main__':
    nets=[n for n in B.tr]; g=lambda rx:[n for n in nets if re.fullmatch(rx,n)]
    BUS={'SRAM data, 486 writes':[(n,driver(n,'U10','U11')) for n in g(r'LD\d+')],'SRAM data, SRAM drives':[(n,driver(n,'U13','U12')) for n in g(r'LD\d+')],'SRAM address':[(n,driver(n,'U8','U9')) for n in g(r'LA\d+|LBE\d_n')],
         '486 data':[(n,driver(n,'U5')) for n in g(r'P_D\d+|P_DP\d')],'486 address':[(n,driver(n,'U5')) for n in g(r'P_A\d+|P_BE\d_n')],'video SRAM':[(n,driver(n,'U41')) for n in g(r'VR_[AD]\d+')],
         'FPGA to FPGA':[(n,driver(n,'U1','U2')) for n in g(r'LK_\w+')],'ISA':[(n,driver(n,'U20','U21','U22','U23','U2')) for n in g(r'I_(D|SA|LA|SD)\d+|ISA_AD\d+')],'Zorro':[(n,driver(n,'U40','U16','U17','U18')) for n in g(r'ZS_A?D?\d+')]}
    VIC=[n for n in nets if re.match(r'CLK50_|P_CLK$|H_CLK|CPU_CLK|SR_(WE|OE|CE)|VR_(WE|OE)|P_ADS|CPU_BRDY|CPU_RDY|ZS_(AS|FCS|DS|UDS|LDS|DOE)|ISA_(IOW|IOR|MEMR|MEMW|SMEM|BCLK|BALE)|CPU_EADS|V_SEL|SR_\w+',n)]
    print(PATH,N,'cells,',nc,'capacitors'); worst=collections.defaultdict(float)
    for k,J in BUS.items():
        J=[(n,d) for n,d in J if d]; V=run(drive(J)); r=[]
        for n in VIC:
            d=driver(n,'U1','U2','U33','U43','U41','U40','U5','X1','X2') or next((f'{r_}.{q}' for r_,q,_,_ in B.pad[n]),None); v=pick(V,n,d); r.append((v,n)); worst[n]=max(worst[n],v)
        o=sorted(((*pick(V,n,d,True),n) for n,d in J),reverse=True); r.sort(reverse=True); l=max(o,key=lambda q:q[1])
        print(f'{k:24} {len(J):3} lines  layer moves {max(V[:,of==i].max()-V[:,of==i].min() for i in range(4)):.2f} V at most; on strobes and clocks',', '.join(f'{n} {v:.2f}' for v,n in r[:5]),'; on its own lines',f'{o[0][0]:.2f} ({o[0][2]}), over 0.8 V until {l[1]:.1f} ns after the edge ({l[2]}), mean {np.mean([q[1] for q in o]):.2f} ns')
    print('worst:',', '.join(f'{n} {v:.2f}' for n,v in sorted(worst.items(),key=lambda q:-q[1])[:14]))
