# Puts new small parts on a routed board where there is room, with their own holes to the supply and ground layers: the capacitors of build/full/join.json, the test pads and
# the bench header. Existing copper stays. addparts.py in.kicad_pcb out.kicad_pcb
import sys,os,math,json; import pcbnew as P, xml.etree.ElementTree as E
from shapely.geometry import box,LineString,Point; from shapely.strtree import STRtree
H=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,H); import necks
SRC,DST=sys.argv[1:3]; ROOT=os.path.dirname(H); FP='/usr/share/kicad/footprints/'; m=P.ToMM; mm=P.FromMM; b=P.LoadBoard(SRC); CU=(P.F_Cu,P.In2_Cu,P.In3_Cu,P.B_Cu)
r=E.parse(ROOT+'/build/full/netlist.xml').getroot(); comp={c.get('ref'):c for c in r.iter('comp')}; net={(x.get('ref'),x.get('pin')):n.get('name') for n in r.iter('net') for x in n.iter('node')}
A={n:necks.area(b,n).buffer(.36).buffer(-.36).buffer(-.45) for n in('+3V3','+5V','VCPU','+1V1')}
KEEP=[box(200,54,203.6,118),box(203.6,80.5,218,85),box(200,92,224,109),box(204,117.6,252,119.8),box(176,117.6,200,123.9),box(190.6,67,194.9,87.5),box(196,47.3,220,51.7),box(61,118.6,170,123)]   # no ground holes in the tight stretches of the supply strips
bb=lambda q:box(m(q.GetX()),m(q.GetY()),m(q.GetRight()),m(q.GetBottom()))
def scan():
    c={l:[] for l in CU}; pads=[]; holes=[]; yard={P.F_CrtYd:[],P.B_CrtYd:[]}
    for f in b.GetFootprints():
        for p in f.Pads():
            for l in CU:
                if p.IsOnLayer(l): c[l].append((bb(p.GetBoundingBox()),p.GetNetname()))
            pads.append(bb(p.GetBoundingBox()))
            if p.HasHole(): holes.append(Point(m(p.GetPosition().x),m(p.GetPosition().y)).buffer(m(p.GetDrillSize().x)/2))
        for l in yard:
            z=[g.GetBoundingBox() for g in f.GraphicalItems() if g.GetLayer()==l]
            if z: yard[l].append(box(min(m(k.GetX()) for k in z),min(m(k.GetY()) for k in z),max(m(k.GetRight()) for k in z),max(m(k.GetBottom()) for k in z)))
    for t in b.GetTracks():
        a,z=t.GetStart(),t.GetEnd()
        if t.GetClass()=='PCB_VIA':
            g=Point(m(a.x),m(a.y)).buffer(m(t.GetWidth())/2); holes.append(Point(m(a.x),m(a.y)).buffer(m(t.GetDrillValue())/2)); pads.append(g)
            for l in CU: c[l].append((g,t.GetNetname()))
        elif t.GetLayer() in c: c[t.GetLayer()].append((LineString([(m(a.x),m(a.y)),(m(z.x),m(z.y))]).buffer(m(t.GetWidth())/2),t.GetNetname(),1))
    return c,{l:STRtree([q[0] for q in v]) for l,v in c.items()},pads,STRtree(pads),holes,STRtree(holes),yard,{l:STRtree(v) for l,v in yard.items()}
import re
FIX=re.compile(r'L[AD]\d+|LBE\d_n|SR_\w+|VR_\w+|H_CLK|P_CLK|CPU_CLK|CK_.|CLK50_.|PI_\w+|TM_\w+|\+.*|GND|VC.*|SW\d+|FB\d+|.*BAT|HDMI_5V|')      # these stay; tracks of others may be pushed aside
def tracks_only(S,l,n): return not FIX.fullmatch(n)
def free(S,l,g,n,gap=.16):
    c,t=S[0][l],S[1][l]
    for k in t.query(g.buffer(gap),predicate='intersects'):
        if c[k][1]==n: continue
        if len(c[k])<3 or FIX.fullmatch(c[k][1]): return False
        PUSH.add(c[k][1])
    return True
PUSH=set(); AGAIN=set()
def viaok(S,x,y,n):
    if not(51<x<343.8 and 29.8<y<123.6): return False
    if n in A and not A[n].contains(Point(x,y)): return False
    if n=='GND' and any(k.contains(Point(x,y)) for k in KEEP): return False
    g=Point(x,y).buffer(.25)
    return all(free(S,l,g,n) for l in CU) and not len(S[3].query(g.buffer(.02),predicate='intersects')) and not len(S[5].query(Point(x,y).buffer(.1+.25),predicate='intersects'))
def put(ref,T,sides,reach=12):
    lib,name=comp[ref].findtext('footprint').split(':'); S=scan(); best=None
    for side in sides:
        for ang in((0,90,180,270) if ref[0]!='T' else (0,)):
            f=P.FootprintLoad(FP+lib+'.pretty',name); f.SetReference(ref); b.Add(f); f.SetPosition(P.VECTOR2I(0,0))
            if side: f.Flip(f.GetPosition(),False)
            f.SetOrientationDegrees(ang); lay=P.B_Cu if side else P.F_Cu; cy=P.B_CrtYd if side else P.F_CrtYd; pd=[(p.GetNumber(),bb(p.GetBoundingBox()),m(p.GetPosition().x),m(p.GetPosition().y),p.HasHole()) for p in f.Pads()]
            z=[g.GetBoundingBox() for g in f.GraphicalItems() if g.GetLayer()==cy]; yd=box(min(m(k.GetX()) for k in z),min(m(k.GetY()) for k in z),max(m(k.GetRight()) for k in z),max(m(k.GetBottom()) for k in z)); n_=int(reach/.25); z=None; b.Delete(f)
            for i in range(-n_,n_+1):
                for j in range(-n_,n_+1):
                    x,y=T[0]+.25*i,T[1]+.25*j; d=math.hypot(.25*i,.25*j)+(0 if side==sides[0] else 4)
                    if best and d>=best[0] or not(52<x<342 and 31<y<122): continue
                    from shapely.affinity import translate as tr
                    if S[7][cy].geometries.size and len(S[7][cy].query(tr(yd,x,y),predicate='intersects')): continue
                    vs=[]; PUSH.clear(); need=set()
                    for num,g,px,py,hole in pd:
                        n=net[ref,num]; q=tr(g,x,y)
                        if hole:
                            PUSH.clear(); ok=all(free(S,l,q,n) for l in CU); need|=PUSH
                            if not ok or len(S[3].query(q.buffer(.2),predicate='intersects')) or n in A and not A[n].contains(q): vs=None; break
                            continue
                        PUSH.clear(); ok=free(S,lay,q,n); need|=PUSH
                        if not ok or any(S[2][k].intersects(q.buffer(.02)) for k in S[3].query(q.buffer(.02))): vs=None; break
                        w,h=(g.bounds[2]-g.bounds[0])/2,(g.bounds[3]-g.bounds[1])/2; X,Y=x+px,y+py; o=[]
                        for ux,uy in((1,0),(-1,0),(0,1),(0,-1)):
                            for off in(.31,.5,.75):
                                for sl in(0,.35,-.35):
                                    u,v=X+ux*(w+off)+uy*sl,Y+uy*(h+off)+ux*sl; tk=LineString([(X+uy*sl,Y+ux*sl),(u,v)]).buffer(.2)
                                    if ref[0]=='C' and any(k!=num and tr(g2,x,y).distance(Point(u,v))<.45 for k,g2,*_ in pd): continue
                                    PUSH.clear()
                                    if (n in A or n=='GND') and viaok(S,u,v,n) and free(S,lay,tk,n): o.append((off+3*len(PUSH-need),u,v,X+uy*sl,Y+ux*sl,frozenset(PUSH)))
                        if not o and (n in A or n=='GND'): vs=None; break
                        if o: q_=min(o,key=lambda e:e[0]); vs.append((num,n,q_)); need|=q_[5]
                    if vs is None: continue
                    if len(vs)==2 and math.dist(vs[0][2][1:3],vs[1][2][1:3])<.8: continue
                    if d+2.5*len(need)>=(best[0] if best else 1e9) or n_ and ref[0]!='C' and need: continue
                    best=(d+2.5*len(need),x,y,ang,side,vs,need)
    if not best: print('NO ROOM',ref,T); return
    d,x,y,ang,side,vs,need=best; AGAIN.update(need); f=P.FootprintLoad(FP+lib+'.pretty',name); f.SetFPID(P.LIB_ID(lib,name)); f.SetReference(ref); b.Add(f); f.SetPosition(P.VECTOR2I(mm(x),mm(y)))
    if side: f.Flip(f.GetPosition(),False)
    f.SetOrientationDegrees(ang); c=comp[ref]; f.SetValue(c.findtext('value')); f.SetPath(P.KIID_PATH(c.find('sheetpath').get('tstamps')+c.find('tstamps').text.split()[0]))
    for p in f.Pads(): p.SetNet(b.FindNet(net[ref,p.GetNumber()]))
    for num,n,(_,u,v,X,Y,_) in vs:
        q=P.PCB_VIA(b); q.SetPosition(P.VECTOR2I(mm(u),mm(v))); q.SetWidth(mm(.5)); q.SetDrill(mm(.2)); q.SetNet(b.FindNet(n)); b.Add(q)
        q=P.PCB_TRACK(b); q.SetStart(P.VECTOR2I(mm(X),mm(Y))); q.SetEnd(P.VECTOR2I(mm(u),mm(v))); q.SetWidth(mm(.4)); q.SetLayer(P.B_Cu if side else P.F_Cu); q.SetNet(b.FindNet(n)); b.Add(q)
    print(ref,net[ref,'1'],'wanted',T,'at',(round(x,2),round(y,2)),'back' if side else 'front','%.1f'%d,*sorted(need),flush=True)
have={f.GetReference() for f in b.GetFootprints()}; print(len(have),'parts so far')
for ref,T,s in [('J10',(57,114),(0,)),('TP1',(214,50),(0,)),('TP2',(204,66),(0,)),('TP3',(92,97),(0,)),('TP4',(262,56),(0,)),('TP5',(96,110),(0,)),('TP6',(262,62),(0,))]: 
    if ref not in have: put(ref,T,s,16)
for ref,(n,x,y) in json.load(open(ROOT+'/build/full/join.json')).items():
    if ref not in have: put(ref,(x,y),(1,0))
P.ZONE_FILLER(b).Fill(b.Zones()); P.SaveBoard(DST,b); print('NETS='+','.join(sorted(AGAIN)))
