# Fits the finished layout to PCBWay's limits: 0.2 mm holes in the 0.5 mm rings (0.15 mm of copper all round), round bracket holes,
# and no hole inside a solder pad. fabfix.py board.kicad_pcb
import os,sys,math
os.environ.setdefault('LAYERS','6'); PATH=sys.argv[1]; HERE=os.path.dirname(os.path.abspath(__file__)); R_=open(HERE+'/route_full.py').read(); __file__=HERE+'/route_full.py'; exec(R_[:R_.index("\nif sys.argv[1]=='prep'")])
b=P.LoadBoard(PATH); n=0
for t in b.GetTracks():
    if t.GetClass()=='PCB_VIA' and abs(P.ToMM(t.GetWidth())-.5)<.01: t.SetDrill(mm(.2)); n+=1
print(n,'holes now 0.2 mm')
for r in('H1','H2'):
    for p in b.FindFootprintByReference(r).Pads(): p.SetShape(P.PAD_SHAPE_CIRCLE); p.SetSize(V(7,7)); p.SetDrillShape(P.PAD_DRILL_SHAPE_CIRCLE); p.SetDrillSize(V(4,4))
bad=[]
for f in b.GetFootprints():
    for p in f.Pads():
        if p.GetAttribute()==P.PAD_ATTRIB_PTH: continue
        q=p.GetBoundingBox()
        for t in b.GetTracks():
            if t.GetClass()=='PCB_VIA' and q.Contains(t.GetPosition()): bad.append((f.GetReference(),p,t))
gone=set()
for r,p,v in bad:
    k=xy(v.GetPosition())
    if k in gone: continue
    gone.add(k)
print('holes in pads taken out:',[(r,p.GetNumber(),p.GetNetname()) for r,p,v in bad])
for t in list(b.GetTracks()):
    if t.GetClass()=='PCB_VIA' and xy(t.GetPosition()) in gone: b.Delete(t)
cu=Copper(b)
for t in b.GetTracks():
    if t.GetClass()=='PCB_VIA': cu.add(Point(xy(t.GetPosition())).buffer(P.ToMM(t.GetWidth())/2),None,t.GetNetname()); cu.hole.append((Point(xy(t.GetPosition())),P.ToMM(t.GetDrillValue())/2))
    else: cu.add(LineString([xy(t.GetStart()),xy(t.GetEnd())]).buffer(P.ToMM(t.GetWidth())/2),{t.GetLayer()},t.GetNetname())
seen=set(); smd=STRtree([box(P.ToMM(q.GetX()),P.ToMM(q.GetY()),P.ToMM(q.GetRight()),P.ToMM(q.GetBottom())) for f in b.GetFootprints() for p in f.Pads() if p.GetAttribute()!=P.PAD_ATTRIB_PTH for q in [p.GetBoundingBox()]])
for r,p,_ in bad:                                            # a new hole beside the pad
    n=p.GetNetname(); c=xy(p.GetPosition()); q_=p.GetBoundingBox(); z=(P.ToMM(q_.GetRight()-q_.GetX()),P.ToMM(q_.GetBottom()-q_.GetY())); lay=P.F_Cu if p.IsOnLayer(P.F_Cu) else P.B_Cu
    if (r,p.GetNumber()) in seen or n not in A: continue
    seen.add((r,p.GetNumber())); best=None
    for dx in range(-50,51):
        for dy in range(-50,51):
            v=(c[0]+dx*.06,c[1]+dy*.06); gap=math.hypot(max(abs(v[0]-c[0])-z[0]/2,0),max(abs(v[1]-c[1])-z[1]/2,0)); d=math.dist(v,c)
            if gap<.2 or best and d>=best[0] or not A[n].buffer(-.4).contains(Point(v)) or v[1]>123.9: continue
            s=Point(v); w=min(.3,min(z)); l=LineString([c,v]).buffer(w/2)
            if len(smd.query(s.buffer(.2),predicate='intersects')) or any(s.distance(q)<.1+h+.25 for q,h in cu.hole) or not cu.ok(s.buffer(.25),None,n,.152) or not cu.ok(l,{lay},n,.152): continue
            best=(d,v,w)
    if best: _,v,w=best; via(b,n,*v,.5,.2); track(b,n,'F' if lay==P.F_Cu else 'B',[c,v],w); s=Point(v); cu.add(s.buffer(.25),None,n); cu.hole.append((s,.1)); print('  new hole for',r,p.GetNumber(),'%.1f mm away'%best[0])
    else: print('  no room beside',r,p.GetNumber())
P.ZONE_FILLER(b).Fill(b.Zones()); P.SaveBoard(PATH,b)
