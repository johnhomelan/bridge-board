# Routes one leftover connection on the finished board: a two-layer shortest-path search with full clearance checks.
import heapq,math
import pcbnew as P
import numpy as np
from shapely.geometry import Point,LineString,Polygon
from shapely import contains_xy,prepare
def route(b,name,start,goal,w=.2,d=.5,h=.3,gap=.155,step=.05,margin=6):
    """start, goal: (ref, pad number). Returns points as (x,y,layer) or None."""
    mm=P.ToMM; xy=lambda p:(mm(p.x),mm(p.y))
    def pad(r,n): return [p for p in b.FindFootprintByReference(r).Pads() if p.GetNumber()==n][0]
    A,Z=pad(*start),pad(*goal); a,z=xy(A.GetPosition()),xy(Z.GetPosition())
    x0,x1=min(a[0],z[0])-margin,max(a[0],z[0])+margin; y0,y1=min(a[1],z[1])-margin,max(a[1],z[1])+margin
    nx,ny=int((x1-x0)/step)+1,int((y1-y0)/step)+1; X,Y=np.meshgrid(x0+step*np.arange(nx),y0+step*np.arange(ny),indexing='ij')
    Ls=[P.F_Cu,P.B_Cu]; tr=np.zeros((2,nx,ny),bool); vi=np.zeros((nx,ny),bool)
    def mark(shape,layers,hole=None):
        bx=shape.bounds
        if bx[2]<x0-1 or bx[0]>x1+1 or bx[3]<y0-1 or bx[1]>y1+1: return
        def fill(arr,r):
            q=shape.buffer(r); m=q.bounds; i0,i1=max(0,int((m[0]-x0)/step)),min(nx,int((m[2]-x0)/step)+2); j0,j1=max(0,int((m[1]-y0)/step)),min(ny,int((m[3]-y0)/step)+2)
            if i0<i1 and j0<j1: arr[i0:i1,j0:j1]|=contains_xy(q,X[i0:i1,j0:j1],Y[i0:i1,j0:j1])
        for k in (0,1):
            if layers is None or Ls[k] in layers: fill(tr[k],w/2+gap)
        fill(vi,d/2+gap)
    for f in b.GetFootprints():
        for p in f.Pads():
            if p.GetNetname()==name: continue
            c=xy(p.GetPosition()); s=xy(p.GetSize()); t=math.radians(p.GetOrientation().AsDegrees())
            q=Polygon([(c[0]+u*math.cos(t)+v*math.sin(t),c[1]-u*math.sin(t)+v*math.cos(t)) for u,v in ((-s[0]/2,-s[1]/2),(s[0]/2,-s[1]/2),(s[0]/2,s[1]/2),(-s[0]/2,s[1]/2))])
            mark(q,None if p.GetAttribute()==P.PAD_ATTRIB_PTH else {l for l in Ls if p.IsOnLayer(l)})
    for t in b.GetTracks():
        if t.GetNetname()==name: continue
        if t.GetClass()=='PCB_VIA': mark(Point(xy(t.GetPosition())).buffer(mm(t.GetWidth())/2),None)
        elif t.GetStart()!=t.GetEnd(): mark(LineString([xy(t.GetStart()),xy(t.GetEnd())]).buffer(mm(t.GetWidth())/2),{t.GetLayer()})
    I=lambda p:(round((p[0]-x0)/step),round((p[1]-y0)/step)); s=(*I(a),Ls.index(P.F_Cu)); g=I(z)
    D=[(1,0),(1,1),(0,1),(-1,1),(-1,0),(-1,-1),(0,-1),(1,-1)]; pq=[(0,0,s,-1)]; best={(s,-1):0}; par={}
    while pq:
        _,c,n,dr=heapq.heappop(pq)
        if c>best.get((n,dr),1e9): continue
        if n[:2]==g and n[2]==0:
            path=[]; k=(n,dr)
            while k in par: path.append(k[0]); k=par[k]
            path.append(k[0]); path.reverse(); out=[path[0]]
            for i in range(1,len(path)-1):
                p,q,r=path[i-1],path[i],path[i+1]
                if tuple(np.subtract(q,p))!=tuple(np.subtract(r,q)): out.append(q)
            out.append(path[-1]); pts=[(x0+step*i,y0+step*j,Ls[l]) for i,j,l in out]; pts[0]=(*a,Ls[0]); pts[-1]=(*z,Ls[0]); return pts
        for k,(dx,dy) in enumerate(D):
            m=(n[0]+dx,n[1]+dy,n[2])
            if not(0<=m[0]<nx and 0<=m[1]<ny) or tr[m[2],m[0],m[1]]: continue
            if dr>=0 and min((k-dr)%8,(dr-k)%8)>2: continue
            nc=c+math.hypot(dx,dy)+(0 if dr in(-1,k) else .6)
            if nc<best.get((m,k),1e9): best[(m,k)]=nc; par[(m,k)]=(n,dr); heapq.heappush(pq,(nc+math.hypot(m[0]-g[0],m[1]-g[1]),nc,m,k))
        if not vi[n[0],n[1]]:
            m=(n[0],n[1],1-n[2]); nc=c+60
            if nc<best.get((m,-1),1e9): best[(m,-1)]=nc; par[(m,-1)]=(n,dr); heapq.heappush(pq,(nc+math.hypot(m[0]-g[0],m[1]-g[1]),nc,m,-1))
    return None
def draw(b,name,pts,w,d,h):
    N=b.FindNet(name); mm=P.FromMM
    for p,q in zip(pts,pts[1:]):
        if p[2]!=q[2]: v=P.PCB_VIA(b); v.SetPosition(P.VECTOR2I(mm(p[0]),mm(p[1]))); v.SetWidth(mm(d)); v.SetDrill(mm(h)); v.SetNet(N); b.Add(v)
        else: t=P.PCB_TRACK(b); t.SetStart(P.VECTOR2I(mm(p[0]),mm(p[1]))); t.SetEnd(P.VECTOR2I(mm(q[0]),mm(q[1]))); t.SetLayer(p[2]); t.SetWidth(mm(w)); t.SetNet(N); b.Add(t)
