# Brings a routed board in line with a changed schematic without placing it again: values, links to the schematic, nets of pins, cases that changed, and new small
# parts, each at the free spot nearest to the pin it serves. It lays no tracks. eco.py in.kicad_pcb out.kicad_pcb [NEWREF=REF.PIN ...] (then memroute.py with ONLY=1)
import sys,os,math,re
import pcbnew as P, xml.etree.ElementTree as E
from shapely.geometry import box,LineString,Point
from shapely.strtree import STRtree
SRC,DST=sys.argv[1:3]; NEW=dict(a.split('=') for a in sys.argv[3:]); ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); FP='/usr/share/kicad/footprints/'; m=P.ToMM; mm=P.FromMM
b=P.LoadBoard(SRC); r=E.parse(ROOT+'/build/full/netlist.xml').getroot(); comp={c.get('ref'):c for c in r.iter('comp')}; net={(x.get('ref'),x.get('pin')):n.get('name') for n in r.iter('net') for x in n.iter('node')}
def N(name):
    q=b.FindNet(name)
    if q is None or q.GetNetname()!=name: q=P.NETINFO_ITEM(b,name); b.Add(q)
    return q
def load(ref):
    lib,name=comp[ref].findtext('footprint').split(':'); f=P.FootprintLoad(ROOT+'/full/kicad/bridgeboard.pretty' if lib=='bridgeboard' else FP+lib+'.pretty',name); f.SetFPID(P.LIB_ID(lib,name)); f.SetReference(ref); return f
def finish(f):
    ref=f.GetReference(); c=comp[ref]; f.SetValue(c.findtext('value')); f.SetPath(P.KIID_PATH(c.find('sheetpath').get('tstamps')+c.find('tstamps').text.split()[0]))
    for p in f.Pads():
        n=net.get((ref,p.GetNumber()))
        if n and p.GetNetname()!=n: print('  ',ref,p.GetNumber(),p.GetNetname(),'->',n); p.SetNet(N(n))
have={f.GetReference():f for f in b.GetFootprints()}
for ref in set(have)-set(comp): print('no longer in the schematic:',ref) if ref[0]!='H' else None
for ref,f in list(have.items()):
    if ref in comp and f.GetFPIDAsString()!=comp[ref].findtext('footprint'):
        g=load(ref); b.Add(g); g.SetPosition(f.GetPosition())
        if f.IsFlipped(): g.Flip(g.GetPosition(),False)
        g.SetOrientation(f.GetOrientation()); print('case changed:',ref,f.GetFPIDAsString(),'->',g.GetFPIDAsString()); b.Delete(f); have[ref]=g
for ref,f in have.items():
    if ref in comp: finish(f)
bb=lambda q:box(m(q.GetX()),m(q.GetY()),m(q.GetRight()),m(q.GetBottom()))
for ref in sorted(set(comp)-set(have)):
    ur,up=NEW[ref].split('.'); q=[p for p in have[ur].Pads() if p.GetNumber()==up][0].GetPosition(); T=(m(q.x),m(q.y)); best=None
    for back in(True,False):
        lay=P.B_Cu if back else P.F_Cu; cy=P.B_CrtYd if back else P.F_CrtYd; cu=[]; yard=[]
        for f in b.GetFootprints():
            for p in f.Pads():
                if p.IsOnLayer(lay): cu.append((bb(p.GetBoundingBox()),p.GetNetname()))
            z=[g.GetBoundingBox() for g in f.GraphicalItems() if g.GetLayer()==cy]
            if z: yard.append(box(min(m(k.GetX()) for k in z),min(m(k.GetY()) for k in z),max(m(k.GetRight()) for k in z),max(m(k.GetBottom()) for k in z)))
        for t in b.GetTracks():
            a,z=t.GetStart(),t.GetEnd()
            if t.GetClass()=='PCB_VIA': cu.append((Point(m(a.x),m(a.y)).buffer(m(t.GetWidth())/2),'via'))      # none inside a pad, not even of its own net
            elif t.GetLayer()==lay: cu.append((LineString([(m(a.x),m(a.y)),(m(z.x),m(z.y))]).buffer(m(t.GetWidth())/2),t.GetNetname()))
        ct=STRtree([c[0] for c in cu]); yt=STRtree(yard) if yard else None
        for i in range(-60,61):
            for j in range(-60,61):
                x,y=T[0]+.25*i,T[1]+.25*j; d=math.dist((x,y),T)
                if (best and d>=best[0]) or not(52<x<342 and 31<y<122): continue
                for w,h in((3.36,1.9),(1.9,3.36)):
                    if yt is not None and len(yt.query(box(x-w/2,y-h/2,x+w/2,y+h/2),predicate='intersects')): continue
                    for s in(1,-1):
                        pd=[(box(x+s*k-.6,y-.7,x+s*k+.6,y+.7) if w>h else box(x-.7,y+s*k-.6,x+.7,y+s*k+.6)) for k in(-1,1)]
                        if all(cu[k][1]==net[ref,n] and cu[k][1]!='via' for n,g in zip('12',pd) for k in ct.query(g.buffer(.16),predicate='intersects')): best=(d,x,y,w>h,s,back); break
    assert best,ref; d,x,y,flat,s,back=best; g=load(ref); b.Add(g); g.SetPosition(P.VECTOR2I(mm(x),mm(y)))
    if back: g.Flip(g.GetPosition(),False)
    for ang in(0,90,180,270):
        g.SetOrientationDegrees(ang); q={p.GetNumber():p.GetPosition() for p in g.Pads()}; e=(m(q['2'].x)-m(q['1'].x),m(q['2'].y)-m(q['1'].y))
        if (e[0]*s>1 if flat else e[1]*s>1): break
    else: assert 0
    have[ref]=g; finish(g); print('new:',ref,'at',round(x,2),round(y,2),'back' if back else 'front','%.1f mm from'%d,NEW[ref])
P.SaveBoard(DST,b)
