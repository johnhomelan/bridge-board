# Routes the placed board. Stage 1 (prep): planes, power copper, Specctra export for Freerouting.
# Stage 2 (finish): import the result, fill the zones, run KiCad's design rule check.
import os,sys
import pcbnew as P
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); ISA=os.environ.get('CARD')=='isa'
D=ROOT+('/isa/kicad/' if ISA else '/kicad/'); B=ROOT+('/build/isa/' if ISA else '/build/'); NAME='isa_proto' if ISA else 'z2_janus_proto'; PCB=D+NAME+'.kicad_pcb'
mm=P.FromMM; V=lambda x,y:P.VECTOR2I(mm(x),mm(y)); X0,Y0,X1,Y1=(50.27,50,330.0,135) if ISA else (50,50,179.8,135)
L={'F':P.F_Cu,'G':P.In1_Cu,'P':P.In2_Cu,'B':P.B_Cu}
def net(b,n): return b.FindNet(n)
def zone(b,n,l,pts,pr=0,solid=False,clr=.2):
    z=P.ZONE(b); z.SetLayer(L[l]); z.SetNet(net(b,n)); z.SetAssignedPriority(pr); z.SetLocalClearance(mm(clr)); z.SetMinThickness(mm(.2))
    z.SetThermalReliefGap(mm(.25)); z.SetThermalReliefSpokeWidth(mm(.35)); z.SetPadConnection(P.ZONE_CONNECTION_FULL if solid else P.ZONE_CONNECTION_THERMAL)
    z.SetIslandRemovalMode(P.ISLAND_REMOVAL_MODE_ALWAYS)
    o=z.Outline(); o.NewOutline()
    for x,y in pts: o.Append(mm(x),mm(y))
    b.Add(z); return z
def track(b,n,l,pts,w):
    for a,c in zip(pts,pts[1:]):
        t=P.PCB_TRACK(b); t.SetStart(V(*a)); t.SetEnd(V(*c)); t.SetWidth(mm(w)); t.SetLayer(L[l]); t.SetNet(net(b,n)); t.SetLocked(True); b.Add(t)
def via(b,n,x,y,d=.7,h=.35):
    v=P.PCB_VIA(b); v.SetPosition(V(x,y)); v.SetWidth(mm(d)); v.SetDrill(mm(h)); v.SetNet(net(b,n)); v.SetLocked(True); b.Add(v)
def pad(b,r,n):
    q=[p for p in b.FindFootprintByReference(r).Pads() if p.GetNumber()==str(n)][0].GetPosition(); return P.ToMM(q.x),P.ToMM(q.y)
E0,E1=X0+.5,X1-.5; T,BOT=Y0+.5,123.9
# 1.1 V area on the power layer: under the FPGA, with a corridor to its regulator
CORE=[(98.6,79.6),(117.4,79.6),(117.4,81.5),(173.5,81.5),(173.5,88.5),(117.4,88.5),(117.4,98.4),(98.6,98.4)]
g=.3
AROUND=[(E0,T),(E1,T),(E1,84.9),(173.5+g,84.9),(173.5+g,81.5-g),(117.4+g,81.5-g),(117.4+g,79.6-g),(98.6-g,79.6-g),(98.6-g,98.4+g),(117.4+g,98.4+g),(117.4+g,88.5+g),(173.5+g,88.5+g),(173.5+g,85.1),(E1,85.1),(E1,BOT),(E0,BOT)]
FULL=[(E0,T),(E1,T),(E1,BOT),(E0,BOT)]
FE=179.3; FIVE=[(151,81),(FE,81),(FE,BOT),(159.2,BOT),(159.2,107),(151,107)]
def fanout(b):
    """One short track and via from every surface pad on a plane net down to its plane."""
    import math
    from shapely.geometry import Point,LineString,Polygon,box
    from shapely.ops import unary_union
    core=Polygon(CORE); GAP=.16; xy=lambda p:(P.ToMM(p.x),P.ToMM(p.y)); F_,B_=P.F_Cu,P.B_Cu
    obs=[]                                             # (shape, layers or None for all, net)
    for f in b.GetFootprints():
        for p in f.Pads():
            c=xy(p.GetPosition()); s=xy(p.GetSize()); a=math.radians(p.GetOrientation().AsDegrees()); h=[(-s[0]/2,-s[1]/2),(s[0]/2,-s[1]/2),(s[0]/2,s[1]/2),(-s[0]/2,s[1]/2)]
            q=Polygon([(c[0]+x*math.cos(a)+y*math.sin(a),c[1]-x*math.sin(a)+y*math.cos(a)) for x,y in h])
            obs.append((q,None if p.GetAttribute()==P.PAD_ATTRIB_PTH else {F_ if p.IsOnLayer(F_) else B_},p.GetNetname()))
    for t in b.GetTracks():
        if t.GetClass()=='PCB_VIA': obs.append((Point(xy(t.GetPosition())).buffer(P.ToMM(t.GetWidth())/2),None,t.GetNetname()))
        else: obs.append((LineString([xy(t.GetStart()),xy(t.GetEnd())]).buffer(P.ToMM(t.GetWidth())/2),{t.GetLayer()},t.GetNetname()))
    vias=[(Point(xy(t.GetPosition())),t.GetNetname()) for t in b.GetTracks() if t.GetClass()=='PCB_VIA']; area=box(E0+.5,T+.5,E1-.5,BOT-.35)
    def ok(shape,layers,n): return all(o[2]==n or (o[1] is not None and layers is not None and not(o[1]&layers)) or shape.distance(o[0])>=GAP for o in obs if abs(o[0].centroid.x-shape.centroid.x)<14)
    miss=[]; made=0; jobs=[]
    for f in b.GetFootprints():
        for p in f.Pads():
            n=p.GetNetname()
            if n not in('GND','+3V3','+1V1') or p.GetAttribute()==P.PAD_ATTRIB_PTH: continue
            c=xy(p.GetPosition())
            if any(v[1]==n and v[0].distance(Point(c))<3.2 for v in vias) and f.GetReference() in('L1','L2','C18','C21'): continue
            if (f.GetReference(),p.GetNumber())==('U8','1'): continue
            fine=f.GetReference() in('U1','U2','U3','U4','U10','U11','U12','U13'); jobs.append((0 if f.GetReference()=='U1' else 1 if fine else 2,f,p,n,c,fine))
    for _,f,p,n,c,fine in sorted(jobs,key=lambda j:j[0]):
        lay=F_ if p.IsOnLayer(F_) else B_; s=xy(p.GetSize()); a=math.radians(p.GetOrientation().AsDegrees()); fc=xy(f.GetPosition())
        ax=(math.cos(a),-math.sin(a)) if s[0]>=s[1] else (math.sin(a),math.cos(a)); L_=max(s)/2
        if (fc[0]-c[0])*ax[0]+(fc[1]-c[1])*ax[1]<0: ax=(-ax[0],-ax[1])
        if f.GetReference() in('J1','J4'): ax=(0,-1)
        out=f.GetReference()=='U1' and n=='+3V3'
        if out: ax=(-ax[0],-ax[1])
        d,h,w=(.5,.3,.2) if fine else (.6,.3,.4); best=None
        for r10 in range(0,45):
            for lat10 in ([0]+[q*k for q in range(1,25) for k in(1,-1)]):
                for sg in ((1,) if (fine or f.GetReference() in('J1','J4')) else (1,-1)):
                    r=r10*.1; lat=lat10*.1; k=L_+.12+r if fine or f.GetReference() in('J1','J4') else r; cost=r+abs(lat)*1.1
                    if best and cost>=best[0]: continue
                    v=(c[0]+sg*ax[0]*k-ax[1]*lat,c[1]+sg*ax[1]*k+ax[0]*lat); pv=Point(v)
                    if not area.contains(pv): continue
                    if n=='+3V3' and core.distance(pv)<d/2+.35: continue
                    if n=='+1V1' and not core.buffer(-.3).contains(pv): continue
                    if any(pv.distance(q[0])<h+.26 for q in vias): continue
                    if not fine and LineString([c,v]).length<min(s)/2+d/2 +.05: continue       # not in the pad: solder would wick away
                    if not ok(pv.buffer(d/2),None,n): continue
                    m=(c[0]+ax[0]*(L_+.05),c[1]+ax[1]*(L_+.05)) if fine or f.GetReference() in('J1','J4') else c
                    pts=[c,m,v] if m!=c else [c,v]
                    if not ok(LineString(pts).buffer(w/2),{lay},n): continue
                    best=(cost,v,pts)
        if not best: miss.append((f.GetReference(),p.GetNumber(),n)); continue
        _,v,pts=best; via(b,n,*v,d,h); made+=1; vias.append((Point(v),n)); obs.append((Point(v).buffer(d/2),None,n))
        track(b,n,'F' if lay==F_ else 'B',[q for i,q in enumerate(pts) if i==0 or q!=pts[i-1]],w); obs.append((LineString(pts).buffer(w/2),{lay},n))
    print(made,'plane vias placed; left for the router:',miss)
FIVE_ISA=[(308,105.5),(326,105.5),(326,BOT),(308,BOT)]          # +5 V from ISA finger B3 to C77
def rules(b):
    s=b.GetDesignSettings(); s.m_TrackMinWidth=mm(.15); s.m_MinClearance=mm(.15); s.m_ViasMinSize=mm(.5); s.m_MinThroughDrill=mm(.3); s.m_CopperEdgeClearance=mm(.2); s.m_MinResolvedSpokes=1  # every plane pad also has its own via
    c=s.m_NetSettings.m_DefaultNetClass; c.SetClearance(mm(.15)); c.SetTrackWidth(mm(.2)); c.SetViaDiameter(mm(.6)); c.SetViaDrill(mm(.3))
def power(b):
    for u,ind,rt,rb,out,fb,sw in (('U7','L1','R24','R25','+3V3','FB33','SW33'),('U8','L2','R26','R27','+1V1','FB11','SW11')):
        a=pad(b,u,3); c=pad(b,ind,1); track(b,sw,'F',[a,(c[0],a[1])],.6)
        x,y=pad(b,ind,2); k=pad(b,'C18' if u=='U7' else 'C21',1); track(b,out,'F',[(x,k[1]),k],1.0)
        vy=y+2.9; xs=[x+.6+.95*i for i in range(4)]
        for q in xs: via(b,out,q,vy)
        track(b,out,'F',[(xs[0],vy),(xs[-1],vy)],.7); track(b,out,'F',[(xs[1],vy),(xs[1],k[1])],1.0); track(b,out,'F',[(xs[2],vy),(xs[2],k[1])],1.0)
        # +5 V: input capacitor straight across to VIN, with vias to the back copper
        i=pad(b,'C17' if u=='U7' else 'C20',1); v=pad(b,u,4); track(b,'+5V','F',[(i[0],v[1]),v],.6)
        for q in(-.5,.5): via(b,'+5V',i[0]+q,i[1]-1.5); track(b,'+5V','F',[(i[0]+q,i[1]-1.5),(i[0]+q*.6,i[1])],.6)
    e=pad(b,'U8',1); track(b,'+3V3','F',[e,(161.7,e[1]),(161.7,87.6),(163.9,87.6),(163.9,89.3)],.25); via(b,'+3V3',163.9,89.3,.6,.3)
    x,y=pad(b,'C14',1); 
    for q in(-1,0,1): via(b,'+5V',x+q,y+(2 if y>115 else -2)); track(b,'+5V','F',[(x+q,y+(2 if y>115 else -2)),(x+q*.6,y)],.8)
    x,_=pad(b,'J1',6)
    for q in(-.45,.45): via(b,'+5V',x+q,123.6); track(b,'+5V','F',[(x+q,123.6),(x+q,126)],.6)
def ses(b,path):
    import re
    st=[[]]
    for m in re.finditer(r'"([^"]*)"|([()])|([^\s()"]+)',open(path).read()):
        if m[2]=='(' : st.append([])
        elif m[2]==')': x=st.pop(); st[-1].append(x)
        else: st[-1].append(m[3] if m[3] is not None else m[1])
    g=lambda l,k:[i for i in l if isinstance(i,list) and i and i[0]==k]
    r=g(st[0][0],'routes')[0]; res=g(r,'resolution')[0]; assert res[1]=='um'; k=1/(1000*float(res[2]))
    have={(t.GetLayer(),*sorted([(t.GetStart().x,t.GetStart().y),(t.GetEnd().x,t.GetEnd().y)])) for t in b.GetTracks() if t.GetClass()=='PCB_TRACK'}
    hv={(t.GetPosition().x,t.GetPosition().y) for t in b.GetTracks() if t.GetClass()=='PCB_VIA'}
    lay={'F.Cu':P.F_Cu,'B.Cu':P.B_Cu,'In1.Cu':P.In1_Cu,'In2.Cu':P.In2_Cu,'In3.Cu':P.In3_Cu,'In4.Cu':P.In4_Cu}
    for n in g(g(r,'network_out')[0],'net'):
        N=b.FindNet(n[1]); assert N,n[1]
        for w in g(n,'wire'):
            p=g(w,'path')[0]; c=[float(v)*k for v in p[3:]]; q=[V(c[i],-c[i+1]) for i in range(0,len(c),2)]
            for a,z in zip(q,q[1:]):
                if (lay[p[1]],*sorted([(a.x,a.y),(z.x,z.y)])) in have or (a.x,a.y)==(z.x,z.y): continue
                t=P.PCB_TRACK(b); t.SetStart(a); t.SetEnd(z); t.SetWidth(mm(float(p[2])*k)); t.SetLayer(lay[p[1]]); t.SetNet(N); b.Add(t)
        for v in g(n,'via'):
            m=re.search(r'_(\d+):(\d+)_um',v[1]); q=V(float(v[2])*k,-float(v[3])*k)
            if (q.x,q.y) in hv: continue
            t=P.PCB_VIA(b); t.SetPosition(q); t.SetWidth(mm(int(m[1])/1000)); t.SetDrill(mm(int(m[2])/1000)); t.SetNet(N); b.Add(t)
if sys.argv[1]=='prep':
    b=P.LoadBoard(PCB); assert not b.GetTracks(),'already routed: run tools/pcb.py first'
    rules(b); b.SetLayerType(P.In1_Cu,P.LT_POWER); b.SetLayerType(P.In2_Cu,P.LT_POWER); power(b); fanout(b)
    P.SaveBoard(B+'powered.kicad_pcb',b)
    zone(b,'GND','G',FULL,solid=True); zone(b,'+3V3','P',AROUND,solid=True); zone(b,'+1V1','P',CORE,solid=True); zone(b,'+5V','B',FIVE)
    if ISA: zone(b,'+5V','B',FIVE_ISA)
    k=P.ZONE(b); k.SetIsRuleArea(True); k.SetDoNotAllowVias(True); k.SetDoNotAllowTracks(False); k.SetDoNotAllowPads(False); k.SetDoNotAllowCopperPour(False); k.SetDoNotAllowFootprints(False)
    k.SetLayerSet(P.LSET.AllCuMask()); o=k.Outline(); o.NewOutline()      # no vias among the gold fingers
    for x,y in ((X0,124.2),(X1,124.2),(X1,Y1),(X0,Y1)): o.Append(mm(x),mm(y))
    b.Add(k)
    P.SaveBoard(B+'fordsn.kicad_pcb',b); print('DSN',P.ExportSpecctraDSN(b,B+'board.dsn'))
else:
    b=P.LoadBoard(B+'powered.kicad_pcb'); ses(b,B+'board.ses'); rules(b)
    sys.path.insert(0,ROOT+'/tools'); import lastnet,math
    x5,_=pad(b,'J1',5); track(b,'+5V','B',[(x5,126),(x5,122.5)],1.2)    # second +5 V finger, straight into the back copper
    import join; from shapely.geometry import Polygon as SP,LineString as LS; from shapely.ops import unary_union
    ln=lambda t,r:LS([(P.ToMM(q.x),P.ToMM(q.y)) for q in (t.GetStart(),t.GetEnd())]).buffer(r)
    five=[t for t in b.GetTracks() if t.GetNetname()=='+5V' and t.GetClass()=='PCB_TRACK' and t.GetLayer()==P.F_Cu]
    wide=unary_union([ln(t,P.ToMM(t.GetWidth())/2) for t in five if t.GetWidth()>mm(.5)]+[LS([(P.ToMM(p.GetPosition().x),P.ToMM(p.GetPosition().y))]*2).buffer(.45) for f in b.GetFootprints() if f.GetReference() in('C14','C17','C20') for p in f.Pads() if p.GetNetname()=='+5V'])
    for t in five:                                            # thin stubs lying wholly inside the wide +5 V tracks
        if t.GetWidth()<mm(.3) and wide.contains(ln(t,.01)): b.Delete(t)
    left=[]                                                   # signals Freerouting left out altogether
    for n in {p.GetNetname() for f in b.GetFootprints() for p in f.Pads()}-{'','GND','+3V3','+1V1','+5V'}:
        q=[(f.GetReference(),p.GetNumber()) for f in b.GetFootprints() for p in f.Pads() if p.GetNetname()==n]
        if len(q)==2 and not any(t.GetNetname()==n for t in b.GetTracks()): left.append((n,*sorted(q)))
    for n,s,g_ in left:
        r=lastnet.route(b,n,s,g_); assert r,n; lastnet.draw(b,n,r,.2,.5,.3); print('hand-routed',n,'in',len(r),'points')
    for f in b.GetFootprints():                               # labels for the capacitors under the FPGA
        c=f.GetPosition(); dx,dy=P.ToMM(c.x)-108,P.ToMM(c.y)-89
        if f.IsFlipped() and max(abs(dx),abs(dy))<9:
            t=f.Reference(); t.SetVisible(abs(dx)<=6.6 or abs(dy)>=6 or (abs(dy)<3 and f.GetReference()!="C46"))   # no room at the corners; all are 100n
    zone(b,'GND','G',FULL,0); zone(b,'+3V3','P',FULL,0); zone(b,'+1V1','P',CORE,1,clr=.3); zone(b,'+5V','B',FIVE,2)
    if ISA: zone(b,'+5V','B',FIVE_ISA,3)
    zone(b,'GND','F',FULL,0); zone(b,'GND','B',FULL,0)
    P.ZONE_FILLER(b).Fill(b.Zones())
    if join.join(b,'+5V',P.In2_Cu,(E0+1,T+1,E1-1,BOT-.6),SP(CORE)): P.ZONE_FILLER(b).Fill(b.Zones())
    P.SaveBoard(PCB,b)
    import json                                               # keep the design rules with the project, or KiCad checks against its defaults
    pro=D+NAME+'.kicad_pro'; j=json.load(open(pro))
    j.setdefault('board',{}).setdefault('design_settings',{}).setdefault('rules',{}).update(min_clearance=.15,min_track_width=.15,min_via_diameter=.5,min_through_hole_diameter=.3,min_copper_edge_clearance=.2,min_resolved_spokes=1)
    n=j.setdefault('net_settings',{}); c=n.setdefault('classes',[{'name':'Default'}])[0]; c.update(name='Default',clearance=.15,track_width=.2,via_diameter=.6,via_drill=.3)
    json.dump(j,open(pro,'w'),indent=2)
    b=P.LoadBoard(PCB); P.WriteDRCReport(b,B+'drc.txt',P.EDA_UNITS_MILLIMETRES,True)
    t=b.GetTracks(); print(len([x for x in t if x.GetClass()=='PCB_TRACK']),'tracks,',len([x for x in t if x.GetClass()=='PCB_VIA']),'vias')
