# Joins separate pieces of a supply net with wide links on the inner power layer. Run after the zones are filled.
import heapq,math
import pcbnew as P
import numpy as np
from shapely.geometry import Point,LineString,Polygon,box
from shapely.ops import unary_union
from shapely import contains_xy
mm=P.ToMM; F,B=P.F_Cu,P.B_Cu
def shapes(b):
    """(net, layers, shape, kind) for all copper on the outer layers"""
    o=[]
    for f in b.GetFootprints():
        for p in f.Pads():
            if not p.IsOnCopperLayer(): continue
            c=p.GetPosition(); s=p.GetSize(); t=math.radians(p.GetOrientation().AsDegrees()); h,v=mm(s.x)/2,mm(s.y)/2
            q=Polygon([(mm(c.x)+u*math.cos(t)+w*math.sin(t),mm(c.y)-u*math.sin(t)+w*math.cos(t)) for u,w in((-h,-v),(h,-v),(h,v),(-h,v))])
            o.append((p.GetNetname(),{l for l in(F,B) if p.IsOnLayer(l)},q,'pad'))
    for t in b.GetTracks():
        n=t.GetNetname(); r=mm(t.GetWidth())/2
        if t.GetClass()=='PCB_VIA': o.append((n,{F,B},Point(mm(t.GetPosition().x),mm(t.GetPosition().y)).buffer(r),'via'))
        else: o.append((n,{t.GetLayer()},LineString([(mm(t.GetStart().x),mm(t.GetStart().y)),(mm(t.GetEnd().x),mm(t.GetEnd().y))]).buffer(r),'track'))
    return o
def pieces(b,net):
    s=[(l,q,k) for n,l,q,k in shapes(b) if n==net]
    for z in b.Zones():
        if z.GetNetname()!=net: continue
        for l in(F,B):
            if not z.IsOnLayer(l): continue
            g=z.GetFilledPolysList(l)
            for i in range(g.OutlineCount()): o=g.Outline(i); s.append(({l},Polygon([(mm(o.CPoint(k).x),mm(o.CPoint(k).y)) for k in range(o.PointCount())]).buffer(0),'zone'))
    par=list(range(len(s)))
    def find(i):
        while par[i]!=i: i=par[i]
        return i
    for i in range(len(s)):
        for j in range(i):
            if s[i][0]&s[j][0] and s[i][1].intersects(s[j][1]): par[find(i)]=find(j)
    g={}
    for i in range(len(s)): g.setdefault(find(i),[]).append(s[i])
    return list(g.values())
def join(b,net,layer,area,avoid,step=.1,d=.6,h=.3,widths=(1.5,1.0,.6)):
    pcs=pieces(b,net)
    if len(pcs)<2: return 0
    x0,y0,x1,y1=area; nx,ny=int((x1-x0)/step)+1,int((y1-y0)/step)+1; X,Y=np.meshgrid(x0+step*np.arange(nx),y0+step*np.arange(ny),indexing='ij')
    def paint(a,q):
        m=q.bounds; i0,i1=max(0,int((m[0]-x0)/step)),min(nx,int((m[2]-x0)/step)+2); j0,j1=max(0,int((m[1]-y0)/step)),min(ny,int((m[3]-y0)/step)+2)
        if i0<i1 and j0<j1: a[i0:i1,j0:j1]|=contains_xy(q,X[i0:i1,j0:j1],Y[i0:i1,j0:j1])
    al=shapes(b); nov=np.zeros((nx,ny),bool)                     # where a new via would hit something
    for n,l,q,k in al:
        if n!=net or k=='pad': paint(nov,q.buffer(d/2+.17))        # and never a via in a pad
    for n,l,q,k in al:
        if n==net and k=='via': paint(nov,q.centroid.buffer(h+.3))   # holes at least 0.25 mm apart
    over=np.zeros((nx,ny),bool)                                 # signal tracks on the back use this layer as their return path
    for n,l,q,k in al:
        if k=='track' and B in l and n not in(net,'GND'): paint(over,q.buffer(.1))
    hard={w:np.zeros((nx,ny),bool) for w in widths}
    for n,l,q,k in al:
        if n!=net and (k=='via' or (k=='pad' and len(l)==2)):
            for w in widths: paint(hard[w],q.buffer(w/2+(.21 if k=='via' else .3)))
    for w in widths: paint(hard[w],avoid.buffer(w/2+.3))
    site=np.full((nx,ny),-1)
    old=[(mm(t.GetPosition().x),mm(t.GetPosition().y)) for t in b.GetTracks() if t.GetClass()=='PCB_VIA' and t.GetNetname()==net]
    cop=[unary_union([q for l,q,k in p]) for p in pcs]
    for i,p in enumerate(pcs):
        a=np.zeros((nx,ny),bool); solid=unary_union([q for l,q,k in p if k!='pad']).buffer(-.02)
        paint(a,solid); a&=~nov; site[a]=i
    olds={}
    for x,y in old:
        if not(x0<=x<=x1-step and y0<=y<=y1-step): continue
        i=min(range(len(pcs)),key=lambda i:cop[i].distance(Point(x,y))); c=(round((x-x0)/step),round((y-y0)/step)); site[c]=i; olds[c]=(x,y)
    N=b.FindNet(net); group=list(range(len(pcs))); done=0; D=[(1,0),(1,1),(0,1),(-1,1),(-1,0),(-1,-1),(0,-1),(1,-1)]; laid=[]
    lut=lambda v,g:np.where(v>=0,np.array(g+[-1])[v],-1)
    def add(p,q,w):
        t=P.PCB_TRACK(b); t.SetStart(P.VECTOR2I(P.FromMM(p[0]),P.FromMM(p[1]))); t.SetEnd(P.VECTOR2I(P.FromMM(q[0]),P.FromMM(q[1]))); t.SetWidth(P.FromMM(w)); t.SetLayer(layer); t.SetNet(N); b.Add(t)
    def drop(c):
        if c in olds: return
        t=P.PCB_VIA(b); t.SetPosition(P.VECTOR2I(P.FromMM(x0+step*c[0]),P.FromMM(y0+step*c[1]))); t.SetWidth(P.FromMM(d)); t.SetDrill(P.FromMM(h)); t.SetNet(N); b.Add(t); olds[c]=(x0+step*c[0],y0+step*c[1])
        paint(nov,Point(olds[c]).buffer(d+.25)); 
    at=lambda c:olds.get(c,(x0+step*c[0],y0+step*c[1]))
    while len(set(group))>1:
        best=None; gs=lut(site,group)
        for w in widths:
            for g0 in sorted(set(group)):
                pq=[(0,tuple(c),None) for c in np.argwhere((gs==g0)&~hard[w]).tolist()]; heapq.heapify(pq); dist={c:0 for _,c,_ in pq}; par={}
                lim=best[0] if best else 200
                while pq:
                    k,c,_=heapq.heappop(pq)
                    if k>dist[c]: continue
                    if k>=lim: break
                    if gs[c]>=0 and gs[c]!=g0: best=(k,w,c,dict(par),g0); break
                    for dx,dy in D:
                        m=(c[0]+dx,c[1]+dy)
                        if not(0<=m[0]<nx and 0<=m[1]<ny) or hard[w][m]: continue
                        nk=k+math.hypot(dx,dy)*step*(6 if over[m] else 1)
                        if nk<dist.get(m,1e9): dist[m]=nk; par[m]=c; heapq.heappush(pq,(nk,m,None))
            if best: break
        assert best,'cannot join '+net
        k,w,c,par,g0=best; path=[c]
        while path[-1] in par: path.append(par[path[-1]])
        ends=[path[0],path[-1]]; g1=gs[path[0]]; out=[path[0]]
        for i in range(1,len(path)-1):
            if tuple(np.subtract(path[i],path[i-1]))!=tuple(np.subtract(path[i+1],path[i])): out.append(path[i])
        out.append(path[-1]); pts=[at(c) if c in ends else (x0+step*c[0],y0+step*c[1]) for c in out]
        for p,q in zip(pts,pts[1:]): add(p,q,w)
        extra=0; length=sum(math.dist(p,q) for p,q in zip(pts,pts[1:]))
        for e,g in zip(ends,(g1,g0)):
            drop(e); seen=[e]
            near=[tuple(m) for m in np.argwhere(gs==g).tolist() if .8<=math.hypot(m[0]-e[0],m[1]-e[1])*step<=2.5]
            for m in sorted(near,key=lambda m:math.hypot(m[0]-e[0],m[1]-e[1])):     # up to two more vias to share the current
                if len(seen)==3: break
                n=max(abs(m[0]-e[0]),abs(m[1]-e[1])); ln=[(round(e[0]+(m[0]-e[0])*i/n),round(e[1]+(m[1]-e[1])*i/n)) for i in range(n+1)]
                if any(hard[widths[-1]][q] for q in ln) or (nov[m] and m not in olds): continue
                if any(math.hypot(m[0]-q[0],m[1]-q[1])*step<.8 for q in seen): continue
                drop(m); add(at(e),at(m),widths[-1]); seen.append(m); extra+=1
        print('joined',net,'at (%.1f,%.1f) to (%.1f,%.1f), %.1f mm long, %.1f mm wide, %d extra vias'%(*pts[0],*pts[-1],length,w,extra))
        group=[g0 if g==g1 else g for g in group]; done+=1
    return done
