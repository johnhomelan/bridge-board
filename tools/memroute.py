# Lays the memory lines again as straight runs along the two rows of SRAM, chip after chip, so that they do not ring like a
# branching tree. Every line is a list of hops from pin to pin; a hop may push others out of its way, for a fee that rises
# each time (negotiated congestion). memroute.py in.kicad_pcb out.kicad_pcb [REF.PIN:width or REF.PIN>REF.PIN:width ...]: connections left open that are to be closed in the same go;
# a supply pin may go down to its supply layer anywhere. For repairs: ONLY=1 leaves the memory lines as they are, NETS=A,B lays these nets again from nothing,
# APART=A,B keeps these at least 0.4 mm from their neighbours where that costs little.
import os,sys,ctypes,subprocess,math,time,collections,re,random
import numpy as np
os.environ.setdefault('LAYERS','6'); SRC,DST=sys.argv[1:3]; EXTRA=[(q.split(':')[0].split('>')[0].split('.'),float(q.split(':')[1])) for q in sys.argv[3:]]; TO={tuple(q.split('>')[0].split('.')):tuple(q.split('>')[1].split(':')[0].split('.')) for q in sys.argv[3:] if '>' in q}; HERE=os.path.dirname(os.path.abspath(__file__)); R_=open(HERE+'/route_full.py').read(); __file__=HERE+'/route_full.py'; exec(R_[:R_.index("\nif sys.argv[1]=='prep'")])
subprocess.check_call(['gcc','-O3','-march=native','-shared','-fPIC',HERE+'/maze.c','-o','/tmp/maze.so','-lm']); M=ctypes.CDLL('/tmp/maze.so'); M.maze2.restype=ctypes.c_int; D_=ctypes.c_double
class Sh(ctypes.Structure): _fields_=[(k,ctypes.c_double) for k in('x0','y0','x1','y1','r')]+[(k,ctypes.c_int) for k in('mask','kind','net')]
SIG=[P.F_Cu,P.In2_Cu,P.In3_Cu,P.B_Cu]; IX={l:i for i,l in enumerate(SIG)}; T_=P.ToMM; G_=.05
b=P.LoadBoard(SRC); PIN={}; ROUND=set(); names={}
netid=lambda n: names.setdefault(n,len(names)+1)
S_=[]                                                        # x0,y0,x1,y1,r,mask,kind,net,owner(-1 fixed, -2 another net's track, >=0 hop),isvia,item
for f in b.GetFootprints():
    for p in f.Pads():
        rnd=p.GetShape()==P.PAD_SHAPE_CIRCLE or p.GetShape()==P.PAD_SHAPE_OVAL and p.GetSize().x==p.GetSize().y; num=p.GetNumber()
        while num and (f.GetReference(),num) in PIN: num+="'"                  # two pads of one number: both must be reached
        q=p.GetBoundingBox(); c=xy(p.GetPosition()); th=p.GetAttribute() in(P.PAD_ATTRIB_PTH,P.PAD_ATTRIB_NPTH); m=15 if th else sum(1<<i for l,i in IX.items() if p.IsOnLayer(l)); n=netid(p.GetNetname()) if p.GetNetname() else 0
        bx=(T_(q.GetX()),T_(q.GetY()),T_(q.GetRight()),T_(q.GetBottom())); S_.append((c[0],c[1],c[0],c[1],T_(p.GetSize().x)/2,m,1,n,-1,0) if rnd else (*bx,0,m,0,n,-1,0)); ROUND.update([(f.GetReference(),num)] if rnd else []); PIN[f.GetReference(),num]=(p.GetNetname(),c,bx,m)
        if th: h=p.GetDrillSize(); S_.append((*c,*c,T_(max(h.x,h.y))/2,15,1,-9,-1,0))
rows=(('U12','U14','U34','U36'),('U13','U15','U35','U37')); pin=lambda net,ref:[(r,p) for (r,p),v in PIN.items() if r==ref and v[0]==net]
HOPS=[]; memo=set(); ONLY=os.environ.get('ONLY'); AGAIN=[n for n in os.environ.get('NETS','').split(',') if n]; APART=os.environ.get('APART','').split(','); MEM=r'L[AD]\d+|LBE\d_n|SR_(OE|WE)_n'
def hop(net,a,z): HOPS.append((net,a,z))
for n in sorted({v[0] for v in PIN.values()}):
    if ONLY or not re.fullmatch(MEM,n): continue
    ch=[[pin(n,u)[0] for u in r if pin(n,u)] for r in rows]; ch=[c for c in ch if c]
    if not ch: continue
    memo.add(n); fp=pin(n,'U1')[0]; buf=[p for u in('U8','U9','U10','U11') for p in pin(n,u)]; rs=[k for k,v in PIN.items() if v[0]==n and k[0][0]=='R']; ends=[]
    for c in ch:
        if n[:3]=='SR_': c=c[::-1]; hop(n,fp,c[0])
        else: hop(n,buf[0],c[0])
        for x,y in zip(c,c[1:]): hop(n,x,y)
        ends.append(c[-1])
    if n[:3]!='SR_': hop(n,min(ends,key=lambda e:math.dist(PIN[e][1],PIN[fp][1])),fp)
    for r_ in rs: hop(n,min([fp]+[e for c in ch for e in c],key=lambda e:math.dist(PIN[e][1],PIN[r_][1])),r_)
    known={x for h in HOPS if h[0]==n for x in h[1:]}
    for k,v in PIN.items():
        if v[0]==n and k not in known: hop(n,min(known,key=lambda e:math.dist(PIN[e][1],v[1])),k)
def tree_(m):                                               # a net as a tree of hops between its pins
    ps=[q for q,v in PIN.items() if v[0]==m]; tree=[ps.pop(0)]
    while ps: a,z=min(((a,z) for a in tree for z in ps),key=lambda e:math.dist(PIN[e[0]][1],PIN[e[1]][1])); ps.remove(z); tree.append(z); hop(m,a,z)
for m_ in AGAIN: memo.add(m_); tree_(m_)
WID={}; GOAL={}
for (r_,p_),w_ in EXTRA:
    n=PIN[r_,p_][0]; o_=[k for k,v in PIN.items() if v[0]==n and k!=(r_,p_) and k[0]!=r_ and (n!='+5V' or k[0] in('J1','J4'))]; hop(n,(r_,p_),TO.get((r_,p_)) or min(o_,key=lambda e:math.dist(PIN[e][1],PIN[r_,p_][1]))); WID[len(HOPS)-1]=w_
    if n in A: GOAL[n]=unary_union([Polygon([xy(o.CPoint(i)) for i in range(o.PointCount())]).buffer(0) for z in b.Zones() if z.GetNetname()==n and z.IsOnLayer(L['P']) for ps in [z.GetFilledPolysList(L['P'])] for o in [ps.Outline(k) for k in range(ps.OutlineCount())]]).buffer(-.3)
print(len(memo),'memory lines,',len(HOPS),'hops')
drop=[]
for t in b.GetTracks():
    if t.GetNetname() in memo: drop.append(t); continue
    a,z=xy(t.GetStart()),xy(t.GetEnd()); v=t.GetClass()=='PCB_VIA'; own=-1 if t.GetNetname() in A or t.GetNetname() in POWER+['P_CLK','CPU_CLK','CLK50_R','CLK50_B','CLK50_C'] or t.GetNetname()[:3] in('TM_','PI_') or ONLY and re.fullmatch(MEM+'|H_CLK|CLK50_[ZV]|CK_.',t.GetNetname()) else -2
    S_.append((*a,*z,T_(t.GetWidth())/2,15 if v else 1<<IX[t.GetLayer()],1,netid(t.GetNetname()),own,1 if v else 0))
    if v: S_.append((*a,*a,T_(t.GetDrillValue())/2,15,1,-9,own,2))
for t in drop: b.Delete(t)
A_=np.array(S_,float); dead=np.zeros(len(A_),bool); extra=[]                      # fixed part; hop copper is kept per hop
lost=collections.Counter(); hist=collections.Counter(); COP={}                      # hop: list of (x0,y0,x1,y1,r,layer index or -1 for a via)
def shapes(h,win):
    net,a,z=HOPS[h]; n=names[net]; x0,y0,x1,y1=win; o=[]; fee=[]
    m=(~dead)&(np.maximum(A_[:,0],A_[:,2])>x0-1)&(np.minimum(A_[:,0],A_[:,2])<x1+1)&(np.maximum(A_[:,1],A_[:,3])>y0-1)&(np.minimum(A_[:,1],A_[:,3])<y1+1)
    for q in A_[m]:
        k=int(q[7]); ow=int(q[8])
        if k==-9: o.append((*q[:5],15,1,3)); fee.append(0)
        elif k==n: continue
        elif net in APART and q[9]==0 and bin(int(q[5])).count('1')==1: o.append((*q[:5],int(q[5]),int(q[6]),0 if ow==-1 else 4)); fee.append(FEE2); o.append((*q[:4],q[4]+.25,int(q[5]),int(q[6]),4)); fee.append(1.2)
        else: o.append((*q[:5],int(q[5]),int(q[6]),0 if ow==-1 else 4)); fee.append(FEE2)
    for g,L in COP.items():
        same=HOPS[g][0]==net
        for c in L:
            if max(c[0],c[2])<x0-1 or min(c[0],c[2])>x1+1 or max(c[1],c[3])<y0-1 or min(c[1],c[3])>y1+1: continue
            v=c[5]<0
            if same:
                if v: o.append((*c[:4],c[4],15,1,5)); fee.append(0); o.append((*c[:4],.15,15,1,3)); fee.append(0)
            else:
                o.append((*c[:4],c[4],15 if v else 1<<c[5],1,4)); fee.append(FEE*(1+hist[g]))
                if not v and (net in APART or HOPS[g][0] in APART): o.append((*c[:4],c[4]+.25,1<<c[5],1,4)); fee.append(1.2)
    for e,k in((a,1),(z,2)):
        _,c,bx,mk=PIN[e]; o.append((*c,*c,(bx[2]-bx[0])/2,mk,1,k) if e in ROUND else (*bx,0,mk,0,k)); fee.append(0)
    return o,fee
def route(h):
    net,a,z=HOPS[h]; pa,pz=PIN[a][1],PIN[z][1]
    for margin in(5,12,30):
        x0=max(50.9,min(pa[0],pz[0])-margin); x1=min(343.9,max(pa[0],pz[0])+margin); y0=max(29.6,min(pa[1],pz[1])-margin); y1=min(125.85 if {a[0],z[0]}&{'J1','J4'} else 123.7,max(pa[1],pz[1])+margin); x0=round(x0/G_)*G_; y0=round(y0/G_)*G_
        W,H=int((x1-x0)/G_),int((y1-y0)/G_); o,fee=shapes(h,(x0,y0,x1,y1)); arr=(Sh*len(o))(*[Sh(*map(float,q[:5]),*map(int,q[5:])) for q in o]); fa=(ctypes.c_float*len(o))(*fee); nov=np.zeros((H,W),np.uint8); pl=np.zeros((H,W),np.uint8); w_=WID.get(h,.16)
        X=x0+G_*np.arange(W); Y=y0+G_*np.arange(H)
        for (r,p),v in PIN.items():                          # no via in or right beside a surface pad
            if v[3]==15 or v[2][2]<x0 or v[2][0]>x1 or v[2][3]<y0 or v[2][1]>y1: continue
            nov[np.ix_((Y>v[2][1]-.27)&(Y<v[2][3]+.27),(X>v[2][0]-.27)&(X<v[2][2]+.27))]=1
        nov[np.ix_((Y>47.3)&(Y<51.7),(X>196)&(X<220))]=1     # the 1.1 V strip in the supply layer stays whole
        nov[np.ix_((Y>54)&(Y<118.5),(X>200.7)&(X<202.8))]=1   # and the 5 V strip up to the regulators
        for u0,v0,u1,v1 in((200.7,54,202.8,118),(203.6,80.5,218,85),(203.6,63,209.5,69),(200,92,224,109),(200,109,204.4,118),(204,117.6,252,123.9),(176,117.6,200,123.9),(190.6,67,194.9,87.5)): nov[np.ix_((Y>v0)&(Y<v1),(X>u0)&(X<u1))]=1     # the tight stretches of the supply strips (necks.py)
        nov[Y>123.7,:]=1                                    # no holes among the contacts
        if h in WID and net in GOAL: import shapely; XX,YY=np.meshgrid(X,Y); pl=shapely.contains_xy(GOAL[net],XX,YY).astype(np.uint8)
        lay=(ctypes.c_int*4)(0,1,2,3); out=(D_*60000)(); ptr=lambda q:q.ctypes.data_as(ctypes.c_void_p)
        n=M.maze2(len(o),arr,fa,4,lay,D_(x0),D_(y0),W,H,D_(G_),D_(w_),D_(.5),D_(.152),D_(.4),ptr(pl),ptr(nov),D_(VC),20000,out)
        if n: break
    if not n: return None
    path=[(round(out[3*i],3),round(out[3*i+1],3),int(out[3*i+2])) for i in range(abs(n))]; L=[(path[0][0],path[0][1],path[0][0],path[0][1],.25,-1)] if n<0 else []; vs=[c for g,q in COP.items() if HOPS[g][0]==net for c in q if c[5]<0]
    for p,q in zip(path,path[1:]):
        if p[2]!=q[2]:
            old=next((v for v in vs if math.dist(v[:2],p[:2])<.12),None); v=old or (p[0],p[1],p[0],p[1],.25,-1)
            if v not in L: L.append(v)
    i=0
    while i<len(path)-1:
        j=i+1
        if path[i][2]!=path[j][2]: i=j; continue
        dx=(round((path[j][0]-path[i][0])/G_),round((path[j][1]-path[i][1])/G_))
        while j+1<len(path) and path[j+1][2]==path[i][2] and (round((path[j+1][0]-path[j][0])/G_),round((path[j+1][1]-path[j][1])/G_))==dx: j+=1
        L.append((*path[i][:2],*path[j][:2],w_/2,path[i][2])); i=j
    return L
def hits(L,net):                                             # which hops and which other tracks this copper runs into
    H=set(); T=set(); n=names[net]
    def d(p,q):                                              # distance between the middle lines
        return LineString([p[:2],p[2:4]]).distance(LineString([q[:2],q[2:4]]))
    for c in L:
        m=.7; lo=(min(c[0],c[2])-m,min(c[1],c[3])-m,max(c[0],c[2])+m,max(c[1],c[3])+m); v=c[5]<0
        for g,Q in COP.items():
            if HOPS[g][0]==net or g in H: continue
            for q in Q:
                if (v or q[5]<0 or q[5]==c[5]) and max(q[0],q[2])>lo[0] and min(q[0],q[2])<lo[2] and max(q[1],q[3])>lo[1] and min(q[1],q[3])<lo[3] and d(c,q)<c[4]+q[4]+.1495: H.add(g); break
        k=np.where((~dead)&(A_[:,8]==-2)&(A_[:,9]<2)&(A_[:,7]!=n)&(np.maximum(A_[:,0],A_[:,2])>lo[0])&(np.minimum(A_[:,0],A_[:,2])<lo[2])&(np.maximum(A_[:,1],A_[:,3])>lo[1])&(np.minimum(A_[:,1],A_[:,3])<lo[3]))[0]
        for i in k:
            q=A_[i]
            if (v or q[9]==1 or int(q[5])==1<<max(c[5],0)) and d(c,tuple(q[:4]))<c[4]+q[4]+.1495: T.add(i)
    return H,T
FEE,FEE2,VC=2.0,6.0,1.2; t0=time.time(); LIMIT=float(os.environ.get('LIMIT','3000')); random.seed(1)
todo=collections.deque(sorted(range(len(HOPS)),key=lambda h:math.dist(PIN[HOPS[h][1]][1],PIN[HOPS[h][2]][1]))); fail=[]; k=0; cutnets=collections.Counter()
while todo and time.time()-t0<LIMIT:
    h=todo.popleft(); L=route(h); k+=1
    if L is None: fail.append(h); print('no way',HOPS[h]); continue
    H,T=hits(L,HOPS[h][0]); COP[h]=L
    for g in H: COP.pop(g); hist[g]+=1; todo.append(g)
    inv={v:n for n,v in names.items()}
    for m in {inv[int(A_[i,7])] for i in T}:                 # a track of another net is in the way: that net joins the negotiation
        cutnets[m]+=1; dead[(A_[:,7]==names[m])&(A_[:,8]==-2)&(A_[:,9]<2)]=True
        for i in np.where((A_[:,9]==1)&(A_[:,7]==names[m])&(A_[:,8]==-2))[0]:
            if i+1<len(A_) and A_[i+1,9]==2: dead[i+1]=True
        ps=[q for q,v in PIN.items() if v[0]==m]; tree=[ps.pop(0)]
        while ps: a,z=min(((a,z) for a in tree for z in ps),key=lambda e:math.dist(PIN[e[0]][1],PIN[e[1]][1])); ps.remove(z); tree.append(z); hop(m,a,z); todo.append(len(HOPS)-1)
    if k%100==0: print(k,'tries,',len(COP),'of',len(HOPS),'hops laid,',len(cutnets),'other nets cut, %.0f s'%(time.time()-t0),flush=True)
print('laid',len(COP),'open',len(todo)+len(fail),'other nets laid again:',len(cutnets),'%.0f s'%(time.time()-t0))
um=lambda v:int(math.floor(float(v)*1e4+.5))                  # one way of rounding for both sides
gone={(*map(um,A_[i,:4]),int(A_[i,7])) for i in np.where(dead)[0] if A_[i,9]<2}
for t in list(b.GetTracks()):
    if (*map(um,(*xy(t.GetStart()),*xy(t.GetEnd()))),names[t.GetNetname()]) in gone: b.Delete(t)
done=set()
for h,L in COP.items():
    n=HOPS[h][0]
    for c in L:
        if (n,*c) in done or (n,c[2],c[3],c[0],c[1],c[4],c[5]) in done: continue
        done.add((n,*c))
        if c[5]<0: q=P.PCB_VIA(b); q.SetPosition(V(c[0],c[1])); q.SetWidth(mm(.5)); q.SetDrill(mm(.2))
        else: q=P.PCB_TRACK(b); q.SetStart(V(*c[:2])); q.SetEnd(V(*c[2:4])); q.SetWidth(mm(2*c[4])); q.SetLayer(SIG[c[5]])
        q.SetNet(b.FindNet(n)); b.Add(q)
P.ZONE_FILLER(b).Fill(b.Zones()); P.SaveBoard(DST,b)
