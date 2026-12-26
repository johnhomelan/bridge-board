# Places every part on the prototype board. Discards any layout work in the .kicad_pcb.
import os,math,itertools
import pcbnew as P, xml.etree.ElementTree as E
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); ISA=os.environ.get('CARD')=='isa'
D=ROOT+('/isa/kicad/' if ISA else '/kicad/'); B=ROOT+('/build/isa/' if ISA else '/build/'); NAME='isa_proto' if ISA else 'z2_janus_proto'
FP='/usr/share/kicad/footprints/'; mm=P.FromMM; V=lambda x,y:P.VECTOR2I(mm(x),mm(y))
X0,Y0,W,H=50,50,129.8,85.0
Z1=X0+W/2+62.23                      # Zorro pins 1/2
if ISA:                              # ISA fingers, distances from Zorro pin 1: rhaamo/kicad-amiga2000, checked on a photo of an A2386SX
    o=['(footprint "ISA_AT_CardEdge" (version 20221018) (generator pcbnew) (layer "F.Cu")',' (descr "ISA AT card edge as placed on a Commodore bridgeboard. Origin: fingers A1/B1 at the board edge. Rows A and C in front.")',' (attr exclude_from_pos_files exclude_from_bom)',
       ' (fp_text reference "REF**" (at -40 -13) (layer "F.SilkS") (effects (font (size 1 1) (thickness 0.15))))',' (fp_text value "ISA_AT_CardEdge" (at -40 -15) (layer "F.Fab") (effects (font (size 1 1) (thickness 0.15))))']
    for t,x in (('A1',0),('A31',-76.2),('C1',-86.35),('C18',-129.53)):
        o.append(f' (fp_text user "{t}" (at {x} -11.4) (layer "F.SilkS") (effects (font (size 0.9 0.9) (thickness 0.14))))'); o.append(f' (fp_text user "{t.replace("A","B").replace("C","D")}" (at {x} -11.4) (layer "B.SilkS") (effects (font (size 0.9 0.9) (thickness 0.14)) (justify mirror)))')
    for r_,n,x0,l in (('A',31,0,'F'),('B',31,0,'B'),('C',18,-86.35,'F'),('D',18,-86.35,'B')):
        for i in range(n): o.append(f' (pad "{r_}{i+1}" connect rect (at {round(x0-2.54*i,3)} -5.25) (size 1.524 10) (layers "{l}.Cu" "{l}.Mask"))')
    open(D+'bridgeboard.pretty/ISA_AT_CardEdge.kicad_mod','w').write('\n'.join(o)+'\n)\n')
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
if not ISA: put('J2',96.6,58,90)
put('X1',88,72); put('R6',80,70); put('C15',80,73); put('R7',97.5,73.5)
for i,(d,rr) in enumerate((('D1','R8'),('D2','R9'),('D3','R10'))): put(d,56,72+4.5*i,180); put(rr,61.5,72+4.5*i,180)
# power at the right, near the +5 V fingers
def buck(u,cin,ind,rt,rb,c1,x,y): put(cin,x,y,270); put(u,x+5,y,180); put(ind,x+11.6,y); put(c1,x+16.6,y,90); put(rt,x+3,y+4.6); put(rb,x+7.5,y+4.6); lab[u]=(0,-2.9,0); lab[cin]=(-1.9,0,0); lab[ind]=(0,-3.2,0)
buck('U7','C17','L1','R24','R25','C18',154,99); buck('U8','C20','L2','R26','R27','C21',154,85)
put('C23',154,71,90); put('U9',159,71); put('C24',164,71,90); put('FB1',168,71); put('C25',172,71,90)
if ISA:
    put('J4',Z1+142.0,Y0+H)
    # each chip sits over the fingers it serves
    for u,x,y in (('U12',200,115),('U11',224,115),('U10',262,115),('U13',287,115)): put(u,x,y,90)
    n=57
    for u in ('U10','U11','U12','U13'):
        x,y=P.ToMM(F[u].GetPosition().x),P.ToMM(F[u].GetPosition().y)
        for dx,dy in ((-3.4,1.2),(3.4,1.2),(-3.4,-1.2),(3.4,-1.2)): put(f'C{n}',x+dx,y+dy,0,True); lab[f'C{n}']=(0,1.75*(1 if dy>0 else -1),0); n+=1
    put('U14',306,113,90); put(f'C{n}',306,104.5); n+=1
    put('U15',217,98,90); put(f'C{n}',210,98,90); n+=1
    put('U16',262,98,90); put(f'C{n}',255,98,90); n+=1
    put('X2',243,113,0); put(f'C{n}',243,107.5); n+=1
    assert n==77
    put('RN2',188,104.5); put('RN4',224,88.5); put('RN3',252,88.5); put('RN1',297,97.5); put('RN5',276,104)
    put('Q2',150.5,107,90); put('R32',146,107,90)
    put('C77',318,110,90); put('C78',246,121,0); put('C79',192,121,0)
    put('R28',193,109); put('R29',255,107); put('R30',231,108); put('R31',274,109); put('R33',313.5,104)
    for i,k in enumerate((34,35,36,37)): put(f'R{k}',232+4.6*i,95)
    put('R38',321,103.5)
assert done==set(F),set(F)^done
if ISA:                              # three tongues, notches as deep as on the original card
    S,E_=Y0+H-7.8,Y0+H; I1=Z1+142.0; XR=330.0; L0=Z1-124.46-2.4
    c=[(L0,Y0),(XR,Y0),(XR,S),(I1+1.95,S),(I1+1.95,E_),(I1-76.2-1.95,E_),(I1-76.2-1.95,S),(I1-86.35+1.95,S),(I1-86.35+1.95,E_),(I1-129.53-1.95,E_),(I1-129.53-1.95,S),(Z1+2.4,S),(Z1+2.4,E_),(L0,E_)]
else: c=[(X0,Y0),(X0+W,Y0),(X0+W,Y0+H),(X0,Y0+H)]
for i in range(len(c)):
    s=P.PCB_SHAPE(b); s.SetShape(P.SHAPE_T_SEGMENT); s.SetLayer(P.Edge_Cuts); s.SetWidth(mm(.1)); s.SetStart(V(*c[i])); s.SetEnd(V(*c[(i+1)%len(c)])); b.Add(s)
def text(t,x,y,sz=1.0):
    q=P.PCB_TEXT(b); q.SetText(t); q.SetPosition(V(x,y)); q.SetLayer(P.F_SilkS); q.SetTextSize(V(sz,sz)); q.SetTextThickness(mm(sz*.15)); b.Add(q)
text('A2000 bridgeboard',68,55,1.5); text('Zorro prototype rev A - UNTESTED',68,58.5)
for i,t in enumerate(('CONFIGURED','ISA ACTIVE' if ISA else 'PC RUNNING','3V3')): text(t,69+(0 if i<2 else -2.7),72+4.5*i,.8)
if not ISA: text('LINK - 3.3V ONLY',108,62.7,.9)
else: text('Zorro II + ISA test card',255,56,1.5); text('Bevel all finger edges. Gold fingers.',255,59.5)
text('3V3 GND TCK TDI TDO TMS',131.4,51.8,.8); text('RELOAD',142.5,73.4,.8)
for f in F.values():
    t=f.Reference(); t.SetTextSize(V(.8,.8)); t.SetTextThickness(mm(.12)); f.Value().SetVisible(False)
if ISA: lab.update(U15=(0,0,0),U16=(0,0,0),X2=(0,0,0))
for k,(dx,dy,ro) in lab.items():
    t=F[k].Reference(); q=F[k].GetPosition(); t.SetPosition(V(P.ToMM(q.x)+dx,P.ToMM(q.y)+dy)); t.SetTextAngleDegrees(ro); t.SetKeepUpright(True)
P.SaveBoard(D+NAME+'.kicad_pcb',b)
b=P.LoadBoard(D+NAME+'.kicad_pcb'); P.WriteDRCReport(b,B+'drc.txt',P.EDA_UNITS_MILLIMETRES,False)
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
if not ISA: print('J2 pads',[(p.GetNetname(),round(P.ToMM(p.GetPosition().x))) for p in F['J2'].Pads()][:6])
if os.environ.get('VERBOSE'):
    print(cross(fb)); print([(p.GetNumber(),p.GetNetname(),round(P.ToMM(p.GetPosition().x),1),round(P.ToMM(p.GetPosition().y),1)) for p in F['U1'].Pads() if p.GetNumber() in('110','143','1','36','37','72','73','93','108')])
    print([(p.GetNumber(),p.GetNetname(),round(P.ToMM(p.GetPosition().x),1)) for p in F['U3'].Pads() if p.GetNumber() in('1','2','24','25','47','48')])
    from collections import Counter; print(Counter(n for x in cross(bj) for n in x).most_common(16))
