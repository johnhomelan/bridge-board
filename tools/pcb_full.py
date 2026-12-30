# Places every part of the full card. Discards any layout work in the .kicad_pcb.
# The big parts stand where the table below says. The small ones are then put, each in turn and several times over, at the
# free spot with the shortest connections; decoupling capacitors go to a supply pin of their own.
import os,sys,math,json,itertools,collections
import numpy as np, pcbnew as P, xml.etree.ElementTree as E
from scipy.optimize import linear_sum_assignment as lsa
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); D=ROOT+'/full/kicad/'; B=ROOT+'/build/full/'; NAME='bridgeboard486'
FP='/usr/share/kicad/footprints/'; mm=P.FromMM; V=lambda x,y:P.VECTOR2I(mm(float(x)),mm(float(y)))
LAYERS=int(os.environ.get('LAYERS','4')); XL,YT,YB,YS=50.27,29.0,135.0,127.2; Z1=177.13; I1=Z1+142.0
XR=I1+25.4                                                   # the rear edge of an ISA card, 25.4 mm from pin A1; the bracket stands just behind it
r=E.parse(B+'netlist.xml').getroot(); comp={c.get('ref'):c for c in r.iter('comp')}; netof={}
for n in r.iter('net'):
    for x in n.iter('node'): netof[(x.get('ref'),x.get('pin'))]=n.get('name')
sheet={k:c.find('sheetpath').get('names') for k,c in comp.items()}; val={k:c.findtext('value') for k,c in comp.items()}
b=P.BOARD(); b.SetCopperLayerCount(LAYERS); b.GetDesignSettings().SetBoardThickness(mm(1.6)); NI={}
for n in sorted(set(netof.values())): NI[n]=P.NETINFO_ITEM(b,n); b.Add(NI[n])
F={}; pads={}; box={}; thr=set()
for ref,c in comp.items():
    lib,name=c.findtext('footprint').split(':'); f=P.FootprintLoad(D+'bridgeboard.pretty' if lib=='bridgeboard' else FP+lib+'.pretty',name)
    f.SetFPID(P.LIB_ID(lib,name)); f.SetReference(ref); f.SetValue(val[ref]); f.SetPath(P.KIID_PATH(c.find('sheetpath').get('tstamps')+c.find('tstamps').text.split()[0])); b.Add(f); F[ref]=f
    pads[ref]=[]; xs=[]; ys=[]
    for p in f.Pads():
        n=netof.get((ref,p.GetNumber())); q=p.GetPosition(); pads[ref].append((p.GetNumber(),P.ToMM(q.x),P.ToMM(q.y),n))
        if n: p.SetNet(NI[n])
        if p.GetAttribute()==P.PAD_ATTRIB_PTH or p.GetAttribute()==P.PAD_ATTRIB_NPTH: thr.add(ref)
    for g in f.GraphicalItems():
        if g.GetLayer()==P.F_CrtYd: q=g.GetBoundingBox(); xs+=[P.ToMM(q.GetX()),P.ToMM(q.GetRight())]; ys+=[P.ToMM(q.GetY()),P.ToMM(q.GetBottom())]
    box[ref]=(min(xs),min(ys),max(xs),max(ys)) if xs else None
def rot(x,y,a): c,s=round(math.cos(math.radians(a))),round(math.sin(math.radians(a))); return x*c+y*s,-x*s+y*c
def bx(ref,a,back=False):
    x0,y0,x1,y1=box[ref]; 
    if back: y0,y1=-y1,-y0                                  # as KiCad turns a part over
    q=[rot(x,y,a) for x in(x0,x1) for y in(y0,y1)]; return min(p[0] for p in q),min(p[1] for p in q),max(p[0] for p in q),max(p[1] for p in q)
def pp(ref,a,back=False): return [(n,*rot(x,-y if back else y,a),net) for n,x,y,net in pads[ref]]
pos={}                                                       # ref: x, y, angle, back
def put(ref,x,y,a=0,back=False): assert ref in F and ref not in pos,ref; pos[ref]=(x,y,a,back)
def at(ref,pin): x,y,a,k=pos[ref]; return [(x+px,y+py) for n,px,py,_ in pp(ref,a,k) if n==str(pin)][0]
# ---------- the big parts ----------
put('J1',Z1-62.23,YB); put('J4',I1,YB)
put('U5',76.5,57,90)
for u,y in (('U10',37.7),('U11',51.1),('U9',64.5),('U8',77.9)): put(u,107,y)
for k,(lo,hi) in enumerate((('U12','U13'),('U14','U15'),('U34','U35'),('U36','U37'))): put(lo,123.6+13.2*k,45,90); put(hi,123.6+13.2*k,71.5,270)
put('U1',187,58,0); put('U2',184,96.5,0); put('U40',*json.load(open(ROOT+'/tools/full_places.json'))['U40']); put('U41',*json.load(open(ROOT+'/tools/full_places.json'))['U41'])
put('U39',311,58); put('J8',XR-3.5,84,90)
put('H1',I1+20.85,YB-68.45); put('H2',I1+20.85,YB-11.9)      # Keystone 9202: 20.40 or 21.29 from A1, 11.88-11.94 and 68.40-68.51 above the fingers' edge
X=lambda u:sum(q for q in [at(j,n)[0] for j in('J1','J4') for n,_,_,net in pads[j] if net and net in {z for _,_,_,z in pads[u]} and not net.startswith('+') and net!='GND'])/max(1,len([1 for j in('J1','J4') for n,_,_,net in pads[j] if net and net in {z for _,_,_,z in pads[u]} and not net.startswith('+') and net!='GND']))
if os.environ.get('MEANS'): print({u:round(X(u),1) for u in 'U16 U17 U18 U19 U20 U21 U22 U23 U24 U25 U26 U27 U28 U44 RN1 RN2 RN3 RN4 RN6'.split()}); sys.exit()
json_=json.load(open(ROOT+'/tools/full_places.json')) 
for k,v in json_['fixed'].items(): put(k,*v)
def buck(u,cin,ind,rt,rb,c1,x,y): put(cin,x,y,270); put(u,x+4.6,y,180); put(ind,x+10.4,y); put(c1,x+15,y,90); put(rt,x+3,y+3.6); put(rb,x+7.2,y+3.6)
buck('U30','C109','L1','R102','R103','C110',*json_['buck3v3']); buck('U31','C111','L2','R104','R105','C112',*json_['buck1v1']); buck('U38','C8','L3','R65','R66','C9',*json_['buckcpu'])
# ---------- decoupling: which capacitor serves which pin ----------
RAIL={'GND','+3V3','+5V','+1V1','VCPU','VCCAUX','+2V5'}; target={}
def pinsof(u,net): return [(u,n) for n,_,_,z in pads[u] if z==net]
def spread(cs,groups):                                       # groups: lists of pins; one capacitor each, then the pin farthest from those served
    assert len(cs)<=sum(map(len,groups)),(cs,groups); todo=list(cs)
    allp=[p for g in groups for p in g]; got=[]
    for g in groups:
        if todo: target[todo.pop(0)]=g[len(g)//2]; got.append(g[len(g)//2])
    while todo:
        q=max((p for p in allp if p not in got),key=lambda p:min([math.dist(off(p),off(o)) for o in got if o[0]==p[0]] or [99])); target[todo.pop(0)]=q; got.append(q)
def off(p): return next((x,y) for n,x,y,_ in pads[p[0]] if n==p[1])
caps=collections.defaultdict(list)
for k in sorted((k for k in F if k[0]=='C'),key=lambda k:int(k[1:])):
    if k not in pos: caps[(sheet[k].strip('/'),val[k],netof[(k,'1')])].append(k)
def take(n,*k): L=caps[k]; assert len(L)>=n,(k,len(L)); q=L[:n]; caps[k]=L[n:]; return q
G=lambda us,net='+3V3':[pinsof(u,net) for u in us]
spread(take(1,'486 socket and control signals','100n','+3V3'),G(['U6'])); s='486 supply voltage, multiplier'
spread(take(22,s,'100n','VCPU'),G(['U5'],'VCPU')); spread(take(2,s,'10u 10V','VCPU'),G(['U5'],'VCPU'))
spread(take(16,'486 address and data buffers','100n','+3V3'),G(['U8','U9','U10','U11'])); spread(take(17,'SRAM','100n','+3V3'),G('U12 U13 U14 U15 U34 U35 U36 U37 U33'.split()))
spread(take(1,'CPU FPGA','100n','+3V3'),G(['X1'])); spread(take(2,'FPGA configuration and JTAG','100n','+3V3'),G(['U3','U4']))
spread(take(13,'Zorro connector and buffers','100n','+3V3'),G(['U16','U17','U18','U19'])); spread(take(1,'Zorro connector and buffers','47u 10V','+5V'),G(['J1'],'+5V'))
s='ISA interrupts, DMA requests'; spread(take(21,s,'100n','+3V3'),G('U20 U21 U22 U23 U24 U26 U27 U28 X2'.split())); spread(take(1,s,'100n','+5V'),G(['U25'],'+5V')); spread(take(1,s,'100n','+5V'),[pinsof('J4','+5V')]); spread(take(1,s,'47u 10V','+5V'),[pinsof('J4','+5V')[1:]])
s='Zorro FPGA, II or III'; spread(take(12,s,'100n','+3V3'),G(['U40'])); spread(take(4,s,'100n','+3V3'),G(['U44','U45','U47','U48'])); spread(take(1,s,'10u','+3V3'),[pinsof('U40','+3V3')[3:]])
s='Video FPGA and its memory'; spread(take(12,s,'100n','+3V3'),G(['U41'])); spread(take(3,s,'100n','+3V3'),G(['U42','U43'])); spread(take(1,s,'10u','+3V3'),[pinsof('U41','+3V3')[3:]])
s='Power and battery-backed clock'; spread(take(1,s,'100n','+3V3'),G(['U29'])); spread(take(1,s,'1u','+3V3'),G(['U32'])); spread(take(1,s,'10u','+2V5'),G(['U32'],'+2V5')); spread(take(1,s,'10u','VCCAUX'),G(['FB1'],'VCCAUX'))
for u in ('U1','U2'):
    spread(take(8,s,'100n','+1V1'),G([u],'+1V1')); spread(take(4,s,'100n','VCCAUX'),G([u],'VCCAUX')); spread(take(9,s,'100n','+3V3'),G([u])); spread(take(2,s,'1u','+3V3'),[pinsof(u,'+3V3')[::3]]); spread(take(1,s,'10u','+1V1'),[pinsof(u,'+1V1')[2:]])
left={k:v for k,v in caps.items() if v and k[2] in RAIL}; assert not left,left
# ---------- the small parts ----------
S=0.25; NX,NY=int((XR-XL)/S),int((YB-YT)/S); occ=np.zeros((2,NX,NY),np.int16); gx=XL+S*np.arange(NX); gy=YT+S*np.arange(NY)
WIDE={'U1':1.6,'U2':1.6,'U40':1.6,'U41':1.6,'U42':.8,**{u:.7 for u in('U8','U9','U10','U11','U16','U17','U18','U20','U21','U22','U23')}}
def rect(x0,y0,x1,y1): return max(0,int(math.floor((x0-XL)/S))),max(0,int(math.floor((y0-YT)/S))),min(NX,int(math.ceil((x1-XL)/S))),min(NY,int(math.ceil((y1-YT)/S)))
def mark(ref,d):
    if box[ref] is None: return
    x,y,a,k=pos[ref]; q=bx(ref,a,k); w=WIDE.get(ref,0); i0,j0,i1,j1=rect(x+q[0]-w,y+q[1]-w,x+q[2]+w,y+q[3]+w); occ[int(k),i0:i1,j0:j1]+=d
    if ref[0]=='H': occ[1-int(k),i0:i1,j0:j1]+=d             # the bracket's tab may lie on either side
    if ref in thr:
        for _,px,py,_ in pp(ref,a,k): e=.55 if ref=='U5' else 1.2; i0,j0,i1,j1=rect(x+px-e,y+py-e,x+px+e,y+py+e); occ[1-int(k),i0:i1,j0:j1]+=d
big=list(pos); [mark(k,1) for k in big if box[k]]
for l in (0,1):
    for z in json_['keepout'][l]: i0,j0,i1,j1=rect(*z); occ[l,i0:i1,j0:j1]+=1
    e=int(1/S); occ[l,:e]+=1; occ[l,-e:]+=1; occ[l,:,:e]+=1; i0,j0,i1,j1=rect(XL,YS-3.2,XR,YB); occ[l,i0:i1,j0:j1]+=1
small=[k for k in F if k not in pos]; W=collections.defaultdict(lambda:1.0,json_['weight'])
netp=collections.defaultdict(list)
for k in F:
    for n,_,_,z in pads[k]:
        if z and z not in RAIL: netp[z].append((k,n))
def cost1(vals,g,off):                                       # added length along one axis for each place in g
    lo,hi=vals; return np.maximum(hi,g+off)-np.minimum(lo,g+off)
def best(ref):
    out=None; back=ref in target and not target[ref][0] in json_['frontcaps'] and val[ref][:3]!='47u'
    for k in ((True,) if back else (False,)):
        I=np.zeros((NX+1,NY+1),np.int32); I[1:,1:]=(occ[int(k)]>0).cumsum(0).cumsum(1)
        for a in (0,90,180,270):
            q=bx(ref,a,k); m=.12; i0,j0=int(math.floor((q[0]-m)/S)),int(math.floor((q[1]-m)/S)); i1,j1=int(math.ceil((q[2]+m)/S)),int(math.ceil((q[3]+m)/S)); cx=np.zeros(NX); cy=np.zeros(NY)
            for n,px,py,z in pp(ref,a,k):
                if ref in target:
                    if z==netof[target[ref]]: tx,ty=at(*target[ref]); cx+=4*abs(gx+px-tx); cy+=4*abs(gy+py-ty)
                    continue
                if not z or z in RAIL: continue
                o=[at(*q_) for q_ in netp[z] if q_[0]!=ref and q_[0] in pos]
                if o: cx+=W[z]*cost1((min(v[0] for v in o),max(v[0] for v in o)),gx,px); cy+=W[z]*cost1((min(v[1] for v in o),max(v[1] for v in o)),gy,py)
            C=cx[:,None]+cy[None,:]; ii=np.arange(-i0,NX-i1); jj=np.arange(-j0,NY-j1)
            free=(I[ii[0]+i1:ii[-1]+i1+1,jj[0]+j1:jj[-1]+j1+1]-I[ii[0]+i0:ii[-1]+i0+1,jj[0]+j1:jj[-1]+j1+1]-I[ii[0]+i1:ii[-1]+i1+1,jj[0]+j0:jj[-1]+j0+1]+I[ii[0]+i0:ii[-1]+i0+1,jj[0]+j0:jj[-1]+j0+1])==0
            c=np.where(free,C[ii[0]:ii[-1]+1,jj[0]:jj[-1]+1],1e9); u=np.unravel_index(c.argmin(),c.shape)
            if out is None or c[u]<out[0]-1e-6: out=(c[u],(gx[ii[0]+u[0]],gy[jj[0]+u[1]],a,k))
    assert out[0]<1e8,ref; return out
area=lambda k:(box[k][2]-box[k][0])*(box[k][3]-box[k][1]); order=sorted(small,key=lambda k:(0 if k in target and target[k][0] in json_['frontcaps'] else 2 if k in target else 1,-area(k)))
for k in order: c,p=best(k); pos[k]=p; mark(k,1)
last=None
for it in range(12):
    tot=0
    for k in order: mark(k,-1); old=pos.pop(k); c,p=best(k); pos[k]=p; mark(k,1); tot+=c
    print('pass',it,round(tot)); 
    if last and last-tot<2: break
    last=tot
def netlen(z): q=[at(*p) for p in netp[z] if p[0] in pos]; return max(v[0] for v in q)-min(v[0] for v in q)+max(v[1] for v in q)-min(v[1] for v in q)
print('half-perimeter wire length %.0f mm'%sum(netlen(z) for z in netp)); far=sorted(((math.dist(at(k,'1'),at(*t)),k,t) for k,t in target.items()),reverse=True); print('capacitors farthest from their pin',[(round(d,1),k,*t) for d,k,t in far[:8]])
json.dump({'pos':{k:list(map(float,v[:3]))+[bool(v[3])] for k,v in pos.items()},'pads':{k:{n:[float(q) for q in at(k,n)] for n,_,_,_ in pads[k] if n} for k in pos}},open(B+'places.json','w'))
# ---------- write the board ----------
for k,(x,y,a,bk) in pos.items():
    f=F[k]; f.SetPosition(V(x,y))
    if bk: f.Flip(V(x,y),False)
    f.SetOrientationDegrees(a); q=[p for p in f.Pads()][0]; w=pp(k,a,bk)[0]; g=q.GetPosition(); assert abs(P.ToMM(g.x)-x-w[1])<.02 and abs(P.ToMM(g.y)-y-w[2])<.02,(k,a,bk,P.ToMM(g.x)-x,P.ToMM(g.y)-y,w)
L0=Z1-124.46-2.4
c=[(L0,YT),(XR,YT),(XR,YS),(I1+1.95,YS),(I1+1.95,YB),(I1-76.2-1.95,YB),(I1-76.2-1.95,YS),(I1-86.35+1.95,YS),(I1-86.35+1.95,YB),(I1-129.53-1.95,YB),(I1-129.53-1.95,YS),(Z1+2.4,YS),(Z1+2.4,YB),(L0,YB)]
for i in range(len(c)):
    s=P.PCB_SHAPE(b); s.SetShape(P.SHAPE_T_SEGMENT); s.SetLayer(P.Edge_Cuts); s.SetWidth(mm(.1)); s.SetStart(V(*c[i])); s.SetEnd(V(*c[(i+1)%len(c)])); b.Add(s)
def text(t,x,y,sz=1.0,a=0):
    q=P.PCB_TEXT(b); q.SetText(t); q.SetPosition(V(x,y)); q.SetLayer(P.F_SilkS); q.SetTextSize(V(sz,sz)); q.SetTextThickness(mm(sz*.15)); q.SetTextAngleDegrees(a); b.Add(q)
for t in json_['text']: text(*t)
for f in F.values():
    t=f.Reference(); t.SetTextSize(V(.8,.8)); t.SetTextThickness(mm(.12)); f.Value().SetVisible(False)
P.SaveBoard(D+NAME+'.kicad_pcb',b)
b=P.LoadBoard(D+NAME+'.kicad_pcb'); P.WriteDRCReport(b,B+'drc.txt',P.EDA_UNITS_MILLIMETRES,False)
kinds=collections.Counter(l.split(']')[0][1:] for l in open(B+'drc.txt') if l.startswith('[')); print(dict(kinds)); print(sum(1 for k in pos if pos[k][3]),'parts on the back of',len(pos))
