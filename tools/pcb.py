# Places every part on the prototype board. Discards any layout work in the .kicad_pcb.
import os,math,itertools
import pcbnew as P, xml.etree.ElementTree as E
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); D=ROOT+'/kicad/'; B=ROOT+'/build/'
FP='/usr/share/kicad/footprints/'; mm=P.FromMM; V=lambda x,y:P.VECTOR2I(mm(x),mm(y))
X0,Y0,W,H=50,50,129.8,85.0
b=P.BOARD(); b.SetCopperLayerCount(4); b.GetDesignSettings().SetBoardThickness(mm(1.6))
r=E.parse(B+'netlist.xml').getroot(); comp={c.get('ref'):c for c in r.iter('comp')}
net={}
for n in r.iter('net'):
    ni=P.NETINFO_ITEM(b,n.get('name')); b.Add(ni)
    for x in n.iter('node'): net[(x.get('ref'),x.get('pin'))]=ni
F={}
for ref,c in comp.items():
    lib,name=c.find('footprint').text.split(':')
    f=P.FootprintLoad(D+'bridgeboard.pretty' if lib=='bridgeboard' else FP+lib+'.pretty',name)
    f.SetFPID(P.LIB_ID(lib,name)); f.SetReference(ref); f.SetValue(c.find('value').text)
    f.SetPath(P.KIID_PATH(c.find('sheetpath').get('tstamps')+c.find('tstamps').text.split()[0])); b.Add(f); F[ref]=f
    for p in f.Pads():
        if (ref,p.GetNumber()) in net: p.SetNet(net[(ref,p.GetNumber())])
done=set()
def put(ref,x,y,rot=0,back=False):
    f=F[ref]; assert ref not in done,ref; done.add(ref); f.SetPosition(V(x,y))
    if back: f.Flip(V(x,y),False)
    f.SetOrientationDegrees(rot)
lab={}
def pad(ref,n): 
    q=[p for p in F[ref].Pads() if p.GetNumber()==str(n)][0].GetPosition(); return P.ToMM(q.x),P.ToMM(q.y)
put('J1',X0+W/2,Y0+H)
UX,UY=108,89
put('U1',UX,UY,90)
for u,x in (('U4',77.5),('U3',95.5),('U2',144)): put(u,x,116,90)
# buffer decoupling under each buffer, on the back
for u,cs in (('U2',(1,2,3,4)),('U3',(5,6,7,8)),('U4',(9,10,11,12))):
    x=P.ToMM(F[u].GetPosition().x)
    for c,(dx,dy) in zip(cs,((-3.4,1.2),(3.4,1.2),(-3.4,-1.2),(3.4,-1.2))): put(f'C{c}',x+dx,116+dy,0,True); lab[f'C{c}']=(0,1.75*(1 if dy>0 else -1),0)
# FPGA decoupling: slots just inside the pin ring on the back, each matched to its nearest supply pin
slots=[(UX+2.1*i,UY+s*6.8,90) for s in(-1,1) for i in range(-4,5)]+[(UX+s*6.8,UY+1.96*i,0) for s in(-1,1) for i in range(-2,3)]
want=[]
for name,cs in (('+1V1',[*range(26,32),55,56]),('VCCAUX',range(35,39)),('+3V3',range(39,48))):
    pins=[p for p in F['U1'].Pads() if p.GetNetname()==name]; assert len(pins)==len(cs),(name,len(pins))
    want+=[(f'C{c}',(P.ToMM(p.GetPosition().x),P.ToMM(p.GetPosition().y))) for c,p in zip(cs,pins)]
cost=lambda w,s:math.dist(w[1],s[:2]); free=list(range(len(slots))); asg={}
for w in sorted(want,key=lambda w:min(cost(w,s) for s in slots)):
    k=min(free,key=lambda k:cost(w,slots[k])); free.remove(k); asg[w]=k
imp=True
while imp:
    imp=False
    for a,c in itertools.combinations(asg,2):
        if cost(a,slots[asg[a]])+cost(c,slots[asg[c]])>cost(a,slots[asg[c]])+cost(c,slots[asg[a]])+1e-6: asg[a],asg[c]=asg[c],asg[a]; imp=True
for w,k in asg.items():
    put(w[0],*slots[k],True); sx,sy,ro=slots[k]
    lab[w[0]]=(0,3.3*(1 if sy<UY else -1)*(-1 if abs(sx-UX)>6 else 1),0) if ro==90 else (3.4 if sx<UX else -3.4,0,0)
far=max(cost(w,slots[k]) for w,k in asg.items())
for c,(x,y) in {32:(123.5,83),33:(129,83),34:(123.5,86.4),48:(123.5,91),49:(129,91),50:(123.5,94.4),51:(129,94.4),52:(123.5,97.8),53:(129,97.8),54:(123.5,101.2)}.items(): put(f'C{c}',x,y,0,True)
# bus drivers at the right, above edge pins 9, 11 and 19
put('U5',164,116.5,90); put('C13',161,109.5); put('R1',165.4,109.5); put('R2',169.8,109.5); put('C14',175,115,90)
put('Q1',154.5,118.5,90); put('R5',154.5,113.5,90); put('R3',66,113); put('R4',66,117)
# configuration at the FPGA's config side
put('U6',131.5,95,0); put('C16',139.5,95,90); put('R23',124,88)
for i,k in enumerate((11,12,13,14,15,16,17,18)): put(f'R{k}',124.5+4.4*(i%3),67+3.3*(i//3))
put('J3',125,55,90)
for i,k in enumerate((19,20,21,22)): put(f'R{k}',124.5+4.4*i,61.5)
put('SW1',142.5,68)
# clock, link header, LEDs at the top
put('J2',96.6,58,90); put('X1',88,72); put('R6',80,70); put('C15',80,73); put('R7',97.5,73.5)
for i,(d,rr) in enumerate((('D1','R8'),('D2','R9'),('D3','R10'))): put(d,56,72+4.5*i,180); put(rr,61.5,72+4.5*i,180)
# power at the right, near the +5 V fingers
def buck(u,cin,ind,rt,rb,c1,x,y): put(cin,x,y,270); put(u,x+5,y,180); put(ind,x+11.6,y); put(c1,x+16.6,y,90); put(rt,x+3,y+4.6); put(rb,x+7.5,y+4.6); lab[u]=(0,-2.9,0); lab[cin]=(-1.9,0,0); lab[ind]=(0,-3.2,0)
buck('U7','C17','L1','R24','R25','C18',154,99); buck('U8','C20','L2','R26','R27','C21',154,85)
put('C23',154,71,90); put('U9',159,71); put('C24',164,71,90); put('FB1',168,71); put('C25',172,71,90)
assert done==set(F),set(F)^done
for i in range(4):
    c=[(X0,Y0),(X0+W,Y0),(X0+W,Y0+H),(X0,Y0+H)]; s=P.PCB_SHAPE(b); s.SetShape(P.SHAPE_T_SEGMENT); s.SetLayer(P.Edge_Cuts); s.SetWidth(mm(.1)); s.SetStart(V(*c[i])); s.SetEnd(V(*c[(i+1)%4])); b.Add(s)
def text(t,x,y,sz=1.0):
    q=P.PCB_TEXT(b); q.SetText(t); q.SetPosition(V(x,y)); q.SetLayer(P.F_SilkS); q.SetTextSize(V(sz,sz)); q.SetTextThickness(mm(sz*.15)); b.Add(q)
text('A2000 bridgeboard',68,55,1.5); text('Zorro prototype rev A - UNTESTED',68,58.5)
for i,t in enumerate(('CONFIGURED','PC RUNNING','3V3')): text(t,69+(0 if i<2 else -2.7),72+4.5*i,.8)
text('LINK - 3.3V ONLY',108,62.7,.9); text('3V3 GND TCK TDI TDO TMS',131.4,51.8,.8); text('RELOAD',142.5,73.4,.8)
for f in F.values():
    t=f.Reference(); t.SetTextSize(V(.8,.8)); t.SetTextThickness(mm(.12)); f.Value().SetVisible(False)
for k,(dx,dy,ro) in lab.items():
    t=F[k].Reference(); q=F[k].GetPosition(); t.SetPosition(V(P.ToMM(q.x)+dx,P.ToMM(q.y)+dy)); t.SetTextAngleDegrees(ro); t.SetKeepUpright(True)
P.SaveBoard(D+'z2_janus_proto.kicad_pcb',b)
b=P.LoadBoard(D+'z2_janus_proto.kicad_pcb'); P.WriteDRCReport(b,B+'drc.txt',P.EDA_UNITS_MILLIMETRES,False)
# crossings between straight connections
def seg(u,v):
    at=lambda p:(P.ToMM(p.GetPosition().x),P.ToMM(p.GetPosition().y))
    A={p.GetNetname():at(p) for p in F[u].Pads()}
    return [(n,at(q),A[n]) for q in F[v].Pads() for n in [q.GetNetname()] if n in A and (n[:2] in('F_','Z_'))]
def ccw(a,c,d): return (d[1]-a[1])*(c[0]-a[0])>(c[1]-a[1])*(d[0]-a[0])
def cross(S): return [(a[0],c[0]) for a,c in itertools.combinations(S,2) if ccw(a[1],c[1],c[2])!=ccw(a[2],c[1],c[2]) and ccw(a[1],a[2],c[1])!=ccw(a[1],a[2],c[2])]
fb=sum((seg('U1',u) for u in('U2','U3','U4')),[]); bj=sum((seg(u,'J1') for u in('U2','U3','U4','U5','Q1')),[])
print(len(F),'parts placed; farthest 100n from its FPGA pin %.1f mm'%far)
print('FPGA-buffer:',len(fb),'nets,',len(cross(fb)),'straight-line crossings, longest %.0f mm'%max(math.dist(s[1],s[2]) for s in fb))
print('buffer-edge:',len(bj),'nets,',len(cross(bj)),'crossings, longest %.0f mm'%max(math.dist(s[1],s[2]) for s in bj))
print('J2 pads',[(p.GetNetname(),round(P.ToMM(p.GetPosition().x))) for p in F['J2'].Pads()][:6])
if os.environ.get('VERBOSE'):
    print(cross(fb)); print([(p.GetNumber(),p.GetNetname(),round(P.ToMM(p.GetPosition().x),1),round(P.ToMM(p.GetPosition().y),1)) for p in F['U1'].Pads() if p.GetNumber() in('110','143','1','36','37','72','73','93','108')])
    print([(p.GetNumber(),p.GetNetname(),round(P.ToMM(p.GetPosition().x),1)) for p in F['U3'].Pads() if p.GetNumber() in('1','2','24','25','47','48')])
    from collections import Counter; print(Counter(n for x in cross(bj) for n in x).most_common(16))
