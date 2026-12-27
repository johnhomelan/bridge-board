# Closes the connections that the autorouter left open, one at a time, with maze.c. finish_full.py board.kicad_pcb
import os,sys,ctypes,subprocess,math
import numpy as np
os.environ.setdefault('LAYERS','6'); PATH=sys.argv[1]; sys.argv=['x','none']; HERE=os.path.dirname(os.path.abspath(__file__))
R_=open(HERE+'/route_full.py').read(); __file__=HERE+'/route_full.py'; exec(R_[:R_.index("\nif sys.argv[1]=='prep'")])
import shapely
so='/tmp/maze.so'; subprocess.check_call(['gcc','-O3','-march=native','-shared','-fPIC',HERE+'/maze.c','-o',so,'-lm']); M=ctypes.CDLL(so)
class Sh(ctypes.Structure): _fields_=[(k,ctypes.c_double) for k in('x0','y0','x1','y1','r')]+[(k,ctypes.c_int) for k in('mask','kind','net')]
SIG=[P.F_Cu,P.In2_Cu,P.In3_Cu,P.B_Cu] if LAYERS==6 else [P.F_Cu,P.B_Cu]; IX={l:i for i,l in enumerate(SIG)}; ALL=(1<<len(SIG))-1; T_=P.ToMM
def key(i):                                                  # pads of parts loaded from the same library file share their KiCad id
    if i.GetClass()!='PAD': return i.m_Uuid.AsString()
    q=i.GetPosition(); return f'{i.GetParent().GetReference()}/{i.GetNumber()}/{q.x}/{q.y}'
def fixed(i): return i.IsLocked() and not(FORCE[0] and i.GetNetname() in A and T_(i.GetWidth())<(.65 if i.GetClass()=='PCB_VIA' else .45) and T_(i.GetWidth())>.35)
FORCE=[False]                                                # as a last resort a capacitor's own supply via may be moved too
def shapes(b,net,start,goal):
    o=[]
    def add(x0,y0,x1,y1,r,m,k,item):
        i=key(item); n=(0 if item.GetClass()=='PAD' or fixed(item) or (net,item.GetNetname()) in tabu else 4) if item.GetNetname()!=net else 1 if i in start else 2 if i in goal else -1
        if n>=0: o.append((x0,y0,x1,y1,r,m,k,n))
    for f in b.GetFootprints():
        for p in f.Pads():
            q=p.GetBoundingBox(); th=p.GetAttribute() in(P.PAD_ATTRIB_PTH,P.PAD_ATTRIB_NPTH); m=ALL if th else sum(1<<i for l,i in IX.items() if p.IsOnLayer(l)); c=p.GetPosition()
            if p.GetShape()==P.PAD_SHAPE_CIRCLE: add(T_(c.x),T_(c.y),T_(c.x),T_(c.y),T_(p.GetSize().x)/2,m,1,p)
            else: add(T_(q.GetX()),T_(q.GetY()),T_(q.GetRight()),T_(q.GetBottom()),0,m,0,p)
            if th: h=p.GetDrillSize(); o.append((T_(c.x),T_(c.y),T_(c.x),T_(c.y),T_(max(h.x,h.y))/2,ALL,1,3))
    for t in b.GetTracks():
        a=t.GetStart(); z=t.GetEnd(); v=t.GetClass()=='PCB_VIA'
        add(T_(a.x),T_(a.y),T_(z.x),T_(z.y),T_(t.GetWidth())/2,ALL if v else 1<<IX[t.GetLayer()],1,t)
        if v and (fixed(t) or t.GetNetname()==net): o.append((T_(a.x),T_(a.y),T_(a.x),T_(a.y),T_(t.GetDrillValue())/2,ALL,1,3))
    return o
def groups_of(b,net):
    """The separate pieces of copper of a net, each as {id: item}; items are pads, tracks, vias and pieces of filled zones."""
    I=[]                                                     # id, item, shape, layers
    for f in b.GetFootprints():
        for p in f.Pads():
            if p.GetNetname()!=net: continue
            q=p.GetBoundingBox(); th=p.GetAttribute()==P.PAD_ATTRIB_PTH; I.append((key(p),p,box(T_(q.GetX()),T_(q.GetY()),T_(q.GetRight()),T_(q.GetBottom())) if p.GetShape()!=P.PAD_SHAPE_CIRCLE else Point(xy(p.GetPosition())).buffer(T_(p.GetSize().x)/2),None if th else {l for l in SIG if p.IsOnLayer(l)}))
    for t in b.GetTracks():
        if t.GetNetname()==net: I.append((t.m_Uuid.AsString(),t,Point(xy(t.GetPosition())).buffer(T_(t.GetWidth())/2),None) if t.GetClass()=='PCB_VIA' else (t.m_Uuid.AsString(),t,LineString([xy(t.GetStart()),xy(t.GetEnd())]).buffer(T_(t.GetWidth())/2),{t.GetLayer()}))
    for z in b.Zones():
        if z.GetNetname()!=net or z.GetIsRuleArea(): continue
        l=z.GetLayer(); f=z.GetFilledPolysList(l)
        for k in range(f.OutlineCount()):
            o=f.Outline(k); I.append((f'{z.m_Uuid.AsString()}/{l}/{k}',z,Polygon([(T_(o.CPoint(m).x),T_(o.CPoint(m).y)) for m in range(o.PointCount())]).buffer(0),{l}))
    up=list(range(len(I)))
    def top(a):
        while up[a]!=a: up[a]=up[up[a]]; a=up[a]
        return a
    tree=STRtree([x[2] for x in I])
    for a,x in enumerate(I):
        for c in tree.query(x[2],predicate='intersects'):
            y=I[c]
            if c>a and (x[3] is None or y[3] is None or x[3]&y[3]): up[top(a)]=top(int(c))
    g=collections.defaultdict(dict)
    for a,x in enumerate(I): g[top(a)][x[0]]=(x[1],x[2],x[3])
    return [v for v in g.values() if any(i[0].GetClass()=='PAD' for i in v.values())]
G_=.05; cuts=collections.Counter(); tabu=set()       # tabu: who may not cut whom a second time
def close(b,net):
    groups=groups_of(b,net)
    if len(groups)<2: return 0
    groups.sort(key=lambda g:(any(i[0].GetClass()=='ZONE' for i in g.values()),len(g))); s=groups[0]; goal=set().union(*groups[1:]); widths=(.3,.2,.16) if net in POWER else (.16,)
    reach=unary_union([i[1] for g in groups[1:] for i in g.values() if i[0].GetClass()=='ZONE' and L['P'] in i[2]]) if net in A else None
    pts=[xy(i[0].GetPosition()) for i in s.values() if i[0].GetClass()!='ZONE']; best=None
    for margin,w in [(m,w) for m in (8,25,60) for w in widths]+[(300,.16)]:
        gp=[xy(i[0].GetPosition()) for g in groups[1:] for i in g.values() if i[0].GetClass()=='PAD']; near=min(gp,key=lambda q:min(math.dist(q,p) for p in pts)); allp=pts+([near] if net not in A else [])
        x0=max(E0+.1,min(q[0] for q in allp)-margin); x1=min(E1-.1,max(q[0] for q in allp)+margin); y0=max(T+.1,min(q[1] for q in allp)-margin); y1=min(126.8,max(q[1] for q in allp)+margin)
        W=int((x1-x0)/G_); H=int((y1-y0)/G_); L_=shapes(b,net,set(s),goal); arr=(Sh*len(L_))(*[Sh(*q) for q in L_])
        X,Y=np.meshgrid(x0+G_*np.arange(W),y0+G_*np.arange(H)); nov=(Y>123.8).astype(np.uint8)
        pl=shapely.contains_xy(reach.buffer(-.2),X,Y).astype(np.uint8) if net in A else np.zeros((H,W),np.uint8)
        # a via straight through the start itself is allowed only beside a pad, never in it
        for i in s.values():
            i=i[0]
            if i.GetClass()=='PAD' and i.GetAttribute()!=P.PAD_ATTRIB_PTH: q=i.GetBoundingBox(); nov|=((X>T_(q.GetX())-.3)&(X<T_(q.GetRight())+.3)&(Y>T_(q.GetY())-.3)&(Y<T_(q.GetBottom())+.3)).astype(np.uint8)
        lay=(ctypes.c_int*len(SIG))(*range(len(SIG))); out=(ctypes.c_double*600000)(); fn=M.maze; fn.restype=ctypes.c_int
        D_=ctypes.c_double; n=fn(len(L_),arr,len(SIG),lay,D_(x0),D_(y0),W,H,D_(G_),D_(w),D_(.5),D_(.155),D_(.15+.25+.005),pl.ctypes.data_as(ctypes.c_void_p),nov.ctypes.data_as(ctypes.c_void_p),D_(1.5),D_(float(os.environ.get('PRICE','12'))),200000,out)
        if n: break
    if not n: print('no way for',net); return -1
    path=[(round(out[3*i],3),round(out[3*i+1],3),int(out[3*i+2])) for i in range(abs(n))]; k=[path[0]]; ln=0
    for i in range(1,len(path)):
        a,z=path[i-1],path[i]
        if a[2]!=z[2]: via(b,net,a[0],a[1],.5,.3)
    run=[path[0]]; segs=[]
    for i in range(1,len(path)+1):
        if i==len(path) or path[i][2]!=run[-1][2]: segs.append(run); run=[path[i]] if i<len(path) else []
        else: run.append(path[i])
    for r in segs:
        q=[r[0]]
        for i in range(1,len(r)-1):
            if (round(r[i][0]-r[i-1][0],3),round(r[i][1]-r[i-1][1],3))!=(round(r[i+1][0]-r[i][0],3),round(r[i+1][1]-r[i][1],3)): q.append(r[i])
        if len(r)>1: q.append(r[-1])
        for a,z in zip(q,q[1:]):
            t=P.PCB_TRACK(b); t.SetStart(V(*a[:2])); t.SetEnd(V(*z[:2])); t.SetWidth(mm(w)); t.SetLayer(SIG[a[2]]); t.SetNet(net_(b,net)); b.Add(t); ln+=math.dist(a[:2],z[:2])
    if n<0: via(b,net,path[0][0],path[0][1],.5,.3)
    # whatever is in the way now has to go; its net is opened again
    mine=[t for t in b.GetTracks() if t.GetNetname()==net]; tr=STRtree([(Point(xy(t.GetPosition())) if t.GetClass()=='PCB_VIA' else LineString([xy(t.GetStart()),xy(t.GetEnd())])).buffer(T_(t.GetWidth())/2) for t in mine]); gone=collections.Counter()
    for t in list(b.GetTracks()):
        if t.GetNetname()==net or fixed(t): continue
        v=t.GetClass()=='PCB_VIA'; sh=(Point(xy(t.GetPosition())) if v else LineString([xy(t.GetStart()),xy(t.GetEnd())])).buffer(T_(t.GetWidth())/2)
        for i in tr.query(sh.buffer(.26)):
            m=mine[i]; mv=m.GetClass()=='PCB_VIA'; near=sh.distance(tr.geometries[i])
            if (v or mv or t.GetLayer()==m.GetLayer()) and near<.149 or v and mv and math.dist(xy(t.GetPosition()),xy(m.GetPosition()))<.549: gone[t.GetNetname()]+=1; b.Delete(t); break
    for k in gone: cuts[k]+=1; tabu.add((net,k))
    if gone: print('   cut',dict(gone))
    print('closed',net,'%.0f mm'%ln,'down to its supply layer' if n<0 else ''); return 1
net_=lambda b,n:b.FindNet(n)
if __name__=='__main__':
    b=P.LoadBoard(PATH); bad=set()
    names=sorted({p.GetNetname() for f in b.GetFootprints() for p in f.Pads()}-{''})
    for turn in range(40):
        todo=[n for n in names if n not in bad and len(groups_of(b,n))>1]; print('turn',turn,'open:',todo)
        if not todo: break
        for n in sorted(todo,key=lambda n:-cuts[n]):
            for _ in range(30):
                FORCE[0]=False; r=close(b,n)
                if r<0: FORCE[0]=True; r=close(b,n)
                if r<0: bad.add(n)
                if r<=0: break
        P.SaveBoard(PATH,b)
    P.ZONE_FILLER(b).Fill(b.Zones()); P.SaveBoard(PATH,b); b=P.LoadBoard(PATH); P.WriteDRCReport(b,os.path.dirname(PATH)+'/drc2.txt',P.EDA_UNITS_MILLIMETRES,True)
    print(dict(collections.Counter(l.split(']')[0][1:] for l in open(os.path.dirname(PATH)+'/drc2.txt') if l.startswith('[')))); print('could not close:',bad)
