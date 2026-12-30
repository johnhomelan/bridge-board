# A second look at the finished layout for things KiCad's rule check does not judge. review.py [board]
import os,sys,math,collections
import numpy as np, pcbnew as P
from shapely.geometry import Point,Polygon,box,LineString
from shapely.strtree import STRtree
from shapely import contains_xy
from scipy.ndimage import label
from scipy.sparse import coo_matrix
from scipy.sparse.linalg import spsolve
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); b=P.LoadBoard(sys.argv[1] if len(sys.argv)>1 else ROOT+'/full/kicad/bridgeboard486.kicad_pcb'); mm=P.ToMM
pads=[(f.GetReference(),p.GetNumber(),p.GetNetname(),p) for f in b.GetFootprints() for p in f.Pads()]; vias=[t for t in b.GetTracks() if t.GetClass()=='PCB_VIA']; tr=[t for t in b.GetTracks() if t.GetClass()!='PCB_VIA']
B=lambda q:box(mm(q.GetX()),mm(q.GetY()),mm(q.GetRight()),mm(q.GetBottom()))
vp=STRtree([Point(mm(v.GetPosition().x),mm(v.GetPosition().y)) for v in vias]); inpad=[]; rim=[]
for r,n,z,p in pads:
    if p.GetAttribute()==P.PAD_ATTRIB_PTH: continue
    q=B(p.GetBoundingBox())
    for i in vp.query(q.buffer(.3)):
        d=q.distance(vp.geometries[i]); hole=mm(vias[i].GetDrillValue())/2
        if d==0: inpad.append((r,n,z))
        elif d<hole: rim.append((r,n,z,round(d,2)))
print('holes inside solder pads:',len(inpad),inpad[:12]); print('hole edges touching a pad:',len(rim),rim[:12])
sz=collections.Counter((round(mm(v.GetWidth()),2),round(mm(v.GetDrillValue()),2)) for v in vias); print('holes (ring, drill):',dict(sz),' narrowest ring of copper %.3f mm'%min((a-c)/2 for a,c in sz))
print('track widths',dict(collections.Counter(round(mm(t.GetWidth()),2) for t in tr)))
edge=[t for t in b.GetTracks() if max(mm(t.GetStart().x),mm(t.GetEnd().x))>344.53-.35 or min(mm(t.GetStart().y),mm(t.GetEnd().y))<29.35]; print('tracks within 0.35 mm of the rear or top edge:',len(edge))
# every supply pin of a chip: how far to its first via, how many vias
SUP={'+3V3','+1V1','GND','VCPU','+5V','VCCAUX'}
# the supply layers as sheets of resistance
R35=.0172e-3/35e-3; NAME={'+3V3':P.In4_Cu,'+5V':P.In4_Cu,'VCPU':P.In4_Cu,'+1V1':P.In4_Cu,'GND':P.In1_Cu}
def sheet(net,src,loads,g=.5):
    polys=[]
    for z in b.Zones():
        if z.GetNetname()==net and z.GetLayer()==NAME[net]:
            f=z.GetFilledPolysList(NAME[net]); polys=[Polygon([(mm(f.Outline(k).CPoint(i).x),mm(f.Outline(k).CPoint(i).y)) for i in range(f.Outline(k).PointCount())]).buffer(0) for k in range(f.OutlineCount())]
    q=max(polys,key=lambda p:p.area); x=np.arange(50,345,g); y=np.arange(29,125,g); X,Y=np.meshgrid(x,y,indexing='ij'); m=contains_xy(q,X,Y); lab,_=label(m); m=lab==np.bincount(lab[m]).argmax(); idx=-np.ones(m.shape,int); idx[m]=np.arange(m.sum()); n=m.sum(); I,J,V=[],[],[]; D=np.full(n,1e-7)
    for a,c in((idx[:-1],idx[1:]),(idx[:,:-1],idx[:,1:])):
        k=(a>=0)&(c>=0); a,c=a[k],c[k]; np.add.at(D,a,1); np.add.at(D,c,1); I+=[a,c]; J+=[c,a]; V+=[-np.ones(len(a))]*2
    rhs=np.zeros(n); near=lambda px,py: int(np.argmin(np.where(m,(X-px)**2+(Y-py)**2,1e9)))
    fl=lambda px,py: idx.ravel()[near(px,py)]
    for px,py in src: D[fl(px,py)]+=1e4
    at={}
    for (name,px,py),i in loads: k=fl(px,py); rhs[k]-=i*R35*1.4; at[name]=k      # 1.4: the plane is perforated by holes smaller than the grid
    s=spsolve(coo_matrix((np.concatenate(V+[D]),(np.concatenate(I+[np.arange(n)]),np.concatenate(J+[np.arange(n)])))).tocsr(),rhs); w=min(at,key=lambda k:s[at[k]]); return s[at[w]]*1000,w
cen={f.GetReference():(mm(f.GetPosition().x),mm(f.GetPosition().y)) for f in b.GetFootprints()}
def pl(refs,net,total): 
    q=[(f'{r}.{n}',mm(p.GetPosition().x),mm(p.GetPosition().y)) for r,n,z,p in pads if r in refs and z==net]; return [(v,total/len(q)) for v in q]
at=lambda net: [(mm(v.GetPosition().x),mm(v.GetPosition().y)) for v in vias if v.GetNetname()==net]
nearv=lambda net,ref,n: sorted(at(net),key=lambda q:math.dist(q,next((mm(p.GetPosition().x),mm(p.GetPosition().y)) for r,k,z,p in pads if (r,k)==(ref,n))))[:4]
S=['U12','U13','U14','U15','U34','U35','U36','U37']
print('3.3 V, 1.9 A: worst drop %.0f mV at %s'%sheet('+3V3',nearv('+3V3','L1','2'),pl(S,'+3V3',.35)+pl(['U1','U2'],'+3V3',.5)+pl(['U41'],'+3V3',.15)+pl(['U42'],'+3V3',.1)+pl(['U40'],'+3V3',.05)+pl([f'U{i}' for i in(8,9,10,11,16,17,18,20,21,22,23,24,6)],'+3V3',.75)))
print('1.1 V, 0.8 A: worst drop %.0f mV at %s'%sheet('+1V1',nearv('+1V1','L2','2'),pl(['U1'],'+1V1',.5)+pl(['U2'],'+1V1',.3)))
print('486 supply, 1.5 A: worst drop %.0f mV at %s'%sheet('VCPU',nearv('VCPU','L3','2'),pl(['U5'],'VCPU',1.5)))
f5=[(mm(p.GetPosition().x),123.4) for r,n,z,p in pads if r in('J1','J4') and z=='+5V']
print('5 V, 3 A in at the contacts: worst drop %.0f mV at %s'%sheet('+5V',f5,[(('U38',57,97),1.2),(('U30',201.7,57),1.5),(('Pico',321,121),.3)]))
