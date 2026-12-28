# Reads the finished factory files back with gerbonara, rebuilds the connections from copper shapes and holes alone, and compares them
# with the schematic's netlist. Net names in the Gerbers are ignored. Pin positions come from the board file.
import sys,os,glob,math,collections,xml.etree.ElementTree as E
from gerbonara import GerberFile,ExcellonFile
from gerbonara import graphic_primitives as gp
from gerbonara.utils import MM
from shapely.geometry import LineString,Point,Polygon
from shapely.strtree import STRtree
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); G=R+'/build/full/fab/g/bridgeboard486-'
L=[('F','F_Cu.gtl'),('1','In1_Cu.g2'),('2','In2_Cu.g3'),('3','In3_Cu.g4'),('4','In4_Cu.g5'),('B','B_Cu.gbl')]
def arc(c0,c1,c,cw,n=16):
    a0=math.atan2(c0[1]-c[1],c0[0]-c[0]); a1=math.atan2(c1[1]-c[1],c1[0]-c[0]); r=math.dist(c0,c)
    if cw and a1>=a0: a1-=2*math.pi
    if not cw and a1<=a0: a1+=2*math.pi
    return [(c[0]+r*math.cos(a0+(a1-a0)*k/n),c[1]+r*math.sin(a0+(a1-a0)*k/n)) for k in range(n+1)]
def shape(p):
    if isinstance(p,gp.Circle): return Point(p.x,p.y).buffer(p.r,32)
    if isinstance(p,gp.Line): return LineString([(p.x1,p.y1),(p.x2,p.y2)]).buffer(p.width/2,16) if (p.x1,p.y1)!=(p.x2,p.y2) else Point(p.x1,p.y1).buffer(p.width/2,16)
    if isinstance(p,gp.Rectangle):
        c,s=math.cos(p.rotation),math.sin(p.rotation); return Polygon([(p.x+x*c-y*s,p.y+x*s+y*c) for x,y in((-p.w/2,-p.h/2),(p.w/2,-p.h/2),(p.w/2,p.h/2),(-p.w/2,p.h/2))])
    if isinstance(p,gp.Arc): return LineString(arc((p.x1,p.y1),(p.x2,p.y2),(p.cx,p.cy),p.clockwise)).buffer(p.width/2,16)
    if isinstance(p,gp.ArcPoly):
        assert not any(a and a[1] and a[1][0] is not None for a in (p.arc_centers or [])),'arc in a region'
        return Polygon(p.outline).buffer(0)
    raise Exception(type(p))
S=[];LY=[]
for n,f in L:
    k=0
    for o in GerberFile.open(G+f).objects:
        for p in o.to_primitives(MM):
            assert p.polarity_dark,'clear polarity in '+f
            q=shape(p)
            if not q.is_empty: S.append(q); LY.append(n); k+=1
    print(n,k,'shapes')
H=[]
for o in ExcellonFile.open(G+'PTH.drl').objects:
    for p in o.to_primitives(MM): H.append(shape(p) if not isinstance(p,gp.Circle) else Point(p.x,p.y).buffer(p.r,32))
print(len(H),'plated holes'); N=len(S); U=list(range(N+len(H)))
def find(a):
    while U[a]!=a: U[a]=U[U[a]]; a=U[a]
    return a
T={}; 
for n,_ in L:
    ix=[i for i in range(N) if LY[i]==n]; t=STRtree([S[i] for i in ix]); T[n]=(ix,t)
    a,b=t.query([S[i] for i in ix],predicate='intersects')
    for x,y in zip(a,b): U[find(ix[x])]=find(ix[y])
    a,b=t.query(H,predicate='intersects')
    for x,y in zip(a,b): U[find(N+x)]=find(ix[y])
# pins: where the board file puts them, which copper is there
import pcbnew as P
mm=P.ToMM; b=P.LoadBoard(R+'/full/kicad/bridgeboard486.kicad_pcb')
want={(x.get('ref'),x.get('pin')):n.get('name') for n in E.parse(R+'/build/full/netlist.xml').getroot().iter('net') for x in n.iter('node')}
got=collections.defaultdict(set); name=collections.defaultdict(set); lost=[]; seen=0
for f in b.GetFootprints():
    for p in f.Pads():
        k=(f.GetReference(),p.GetNumber())
        if k not in want: continue
        n='F' if p.IsOnLayer(P.F_Cu) else 'B'; ix,t=T[n]; h=t.query(Point(mm(p.GetPosition().x),-mm(p.GetPosition().y)),predicate='intersects')
        if len(h)==0: lost.append(k); continue
        c=find(ix[h[0]]); got[want[k]].add(c); name[c].add(want[k]); seen+=1
opens={n:len(c) for n,c in got.items() if len(c)>1}; shorts=[v for v in name.values() if len(v)>1]
print(seen,'pins found on copper, missing',lost[:5]); print('nets in pieces:',opens); print('nets joined:',shorts[:5]); 
# distances between copper of different nets, and from holes to copper that is not theirs
least=9; near=9
for n,_ in L:
    ix,t=T[n]; a,c=t.query([S[i] for i in ix],predicate='dwithin',distance=.2)
    for x,y in zip(a,c):
        if x<y and find(ix[x])!=find(ix[y]):
            d=S[ix[x]].distance(S[ix[y]])
            if d<least: least=d; at=(n,S[ix[x]].centroid.coords[0])
    a,c=t.query(H,predicate='dwithin',distance=.35)
    for x,y in zip(a,c):
        if find(N+x)!=find(ix[y]): near=min(near,H[x].distance(S[ix[y]]))
print('closest copper of two nets %.3f mm'%least,at); print('closest hole edge to foreign copper %.3f mm'%near)
bad=bool(lost or opens or shorts or least<.1499); print('FAIL' if bad else 'PASS'); sys.exit(bad)
