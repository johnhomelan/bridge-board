# How much copper is left at the tightest cross-section of each supply strip in the supply layer? The cheapest way across it, from one bank to the other, where holes
# cost nothing: that is the total width the current has to get through. necks.py board.kicad_pcb
import sys,math,heapq,pcbnew as P,numpy as np
from shapely.geometry import Polygon
from shapely.ops import unary_union
import shapely
m=P.ToMM; G=.05
def area(b,n,layer=P.In4_Cu):
    o=[]
    for z in b.Zones():
        if z.GetNetname()==n and z.IsOnLayer(layer):
            q=z.GetFilledPolysList(layer); r=lambda c:[(m(c.CPoint(i).x),m(c.CPoint(i).y)) for i in range(c.PointCount())]; o+=[Polygon(r(q.Outline(i)),[r(q.Hole(i,j)) for j in range(q.HoleCount(i))]).buffer(0) for i in range(q.OutlineCount())]
    return unary_union(o)
def cut(A,x0,y0,x1,y1,across):                               # across 'x': banks are left and right of the box; 'y': above and below
    X=np.arange(x0,x1,G); Y=np.arange(y0,y1,G); C=shapely.contains_xy(A,*np.meshgrid(X,Y)); C=C if across=='x' else C.T; H,W=C.shape; D=np.full((H,W),1e9); q=[]
    for i in range(H): D[i,0]=C[i,0]*G; q.append((D[i,0],i,0,-1))
    heapq.heapify(q); par={}
    while q:
        d,i,j,_=heapq.heappop(q)
        if d>D[i,j]: continue
        if j==W-1: break
        for a in(-1,0,1):
            for e in(-1,0,1):
                u,v=i+a,j+e
                if (a or e) and 0<=u<H and 0<=v<W:
                    k=d+(C[i,j]+C[u,v])/2*G*math.hypot(a,e)
                    if k<D[u,v]-1e-9: D[u,v]=k; par[u,v]=(i,j); heapq.heappush(q,(k,u,v,0))
    p=(i,j); o=[]
    while p in par:
        if C[p]: o.append(p[0])
        p=par[p]
    return round(d,2),round(float((Y if across=='x' else X)[int(np.median(o)) if o else i]),1)
# name, net, box, banks, amperes at full load, narrowest allowed. 1 oz inner copper (ORDER.txt): 1.4 mm carries 2 A some 20 degrees warmer (IPC-2221, inner layer)
STRIPS=(('5 V to U30 and U31','+5V',(199.4,57,225,117.5),'x',2.0,1.5),('5 V, contacts J4.B3, B29 to that strip','+5V',(204,117.7,250,124.4),'y',1.2,.9),('5 V, contacts J1, J4.D16 to that strip','+5V',(178,117.7,199.5,124.4),'y',1.5,1.2),('5 V to U38 and the 486','+5V',(61,117.7,170,124.4),'y',1.9,1.3),
        ('1.1 V from L2 to U1','+1V1',(196.5,45.3,212,53.9),'y',.8,.7),('1.1 V through U1, on to U2','+1V1',(176.9,49.5,197.1,67),'x',.35,.6),('1.1 V to U2','+1V1',(190.4,69,195.1,86),'x',.35,.6))
def check(b,say=print):
    bad=0; Z={}
    for name,n,bx,ac,I,w in STRIPS:
        Z.setdefault(n,area(b,n)); d,at=cut(Z[n],*bx,ac); ok=d>=w; bad+=not ok; say(f'{name}: {d:.2f} mm of copper at the tightest place ({"y" if ac=="x" else "x"} {at}), {I} A, at least {w} wanted: {"ok" if ok else "TOO LITTLE"}')
    return bad
if __name__=='__main__': sys.exit(check(P.LoadBoard(sys.argv[1] if len(sys.argv)>1 else 'full/kicad/bridgeboard486.kicad_pcb'))>0)
