# Routes the placed full card. prep: supply areas, wide supply copper, a via for every supply pin, Specctra export for Freerouting.
# finish: import the result, fill the zones, run KiCad's design rule check. The common parts come from route.py.
import os,sys,math,json,collections
os.environ.pop('CARD',None); HERE=os.path.dirname(os.path.abspath(__file__)); S_=open(HERE+'/route.py').read(); __file__=HERE+'/route.py'; exec(S_[:S_.index("if sys.argv[1]=='prep'")])
from shapely.geometry import Point,LineString,Polygon,box
from shapely.ops import unary_union
from shapely.strtree import STRtree
D=ROOT+'/full/kicad/'; B=ROOT+'/build/full/'; NAME='bridgeboard486'; PCB=D+NAME+'.kicad_pcb'; LAYERS=int(os.environ.get('LAYERS','4'))
XL,XR,YT,YB,YS=50.27,344.53,29.0,135.0,127.2; E0,E1,T,BOT=XL+.5,XR-.5,YT+.5,123.9
B=os.environ.get('OUT',B)                                    # work files; two attempts can run side by side
if LAYERS==6: L['P']=P.In4_Cu                                # front, ground, two signal layers, supplies, back
# ---------- the supply layer. 3.3 V is all that is left over ----------
A={'+1V1':unary_union([box(177.4,48.4,196.6,67.6),box(174.4,86.9,193.6,106.1),box(190.9,67,194.6,87.5),box(196,45.8,220,53.4)]),       # inside both rings of FPGA pins, and to the regulator
   'VCPU':unary_union([box(E0,T,100.6,88.8),box(61.0,88,100.6,104)]),                                                                # under the 486
   '+5V':unary_union([box(E0,118.2,322,BOT),box(E0,89.1,60.7,BOT),box(199.9,55,209.5,BOT),box(199.9,75,218,88),box(199.9,90,224,109)])}   # wide, and wider still at the pin rows of J9, RN5 and RN4, which would leave a narrow strip next to nothing (necks.py)
#    along the fingers, up to the regulators
OTHER=unary_union([a.buffer(.3,join_style=2) for a in A.values()]); BOARD=box(E0,T,E1,BOT); A['+3V3']=BOARD.difference(OTHER); A['GND']=BOARD
xy=lambda p:(P.ToMM(p.x),P.ToMM(p.y))
HEAVY={('L1','2'):4,('L2','2'):4,('L3','2'):4,('Q3','2'):3,('Q3','3'):3,('C8','1'):4,('C80','1'):4,('C104','1'):3,('C110','1'):2,('C112','1'):2,('C9','1'):2,('U38','2'):2,('U30','2'):2,('U31','2'):2}
FINE=('TQFP','TSSOP','TSOP','SOIC')
class Copper:                                                # everything that is there already: shape, layers (None: all), net
    def __init__(s,b):
        s.o=[]; s.hole=[]
        for f in b.GetFootprints():
            for p in f.Pads():
                c=xy(p.GetPosition()); z=xy(p.GetSize()); a=math.radians(p.GetOrientation().AsDegrees()); h=[(-z[0]/2,-z[1]/2),(z[0]/2,-z[1]/2),(z[0]/2,z[1]/2),(-z[0]/2,z[1]/2)]
                q=Polygon([(c[0]+x*math.cos(a)+y*math.sin(a),c[1]-x*math.sin(a)+y*math.cos(a)) for x,y in h]); th=p.GetAttribute() in(P.PAD_ATTRIB_PTH,P.PAD_ATTRIB_NPTH)
                s.o.append((q,None if th else {P.F_Cu if p.IsOnLayer(P.F_Cu) else P.B_Cu},p.GetNetname()))
                if th: s.hole.append((Point(c),P.ToMM(max(p.GetDrillSize().x,p.GetDrillSize().y))/2))
        s.new=[]; s.tree=STRtree([x[0] for x in s.o]); s.base=list(s.o)
    def add(s,sh,l,n): s.new.append((sh,l,n))
    def ok(s,sh,l,n,gap=.16):
        zone=sh.buffer(gap); near=[s.base[i] for i in s.tree.query(zone)]+[x for x in s.new if x[0].intersects(zone)]
        return all(x[2]==n or (x[1] is not None and l is not None and not(x[1]&l)) or not x[0].intersects(zone) for x in near)
def wide(b,cu,n,l,pts,w,vias=()):
    sh=LineString(pts).buffer(w/2); assert cu.ok(sh,{L[l]},n,.15),(n,l,pts); track(b,n,l,pts,w); cu.add(sh,{L[l]},n)
    for x,y in vias: v=Point(x,y).buffer(.35); assert cu.ok(v,None,n,.15),('via',n,x,y); via(b,n,x,y); cu.add(v,None,n); cu.hole.append((Point(x,y),.175))
def some(b,cu,n,pts,k):                                      # k vias at the first free places
    for x,y in pts:
        v=Point(x,y)
        if k and cu.ok(v.buffer(.35),None,n,.16) and all(v.distance(q)>=.175+r+.25 for q,r in cu.hole): via(b,n,x,y); cu.add(v.buffer(.35),None,n); cu.hole.append((v,.175)); k-=1
    assert not k,('no room for vias',n,pts[0],k)
def supplies(b,cu):
    for u,c,ind in (('U30','C109','L1'),('U31','C111','L2'),('U38','C8','L3')):
        sw={'U30':'SW33','U31':'SW11','U38':'SWC'}[u]; a=pad(b,u,3); q=pad(b,ind,1); wide(b,cu,sw,'F',[a,(q[0]-.3,a[1])],.6)
        a=pad(b,u,4); q=pad(b,c,1); wide(b,cu,'+5V','F',[(q[0],a[1]),a],.6)
    for ind,c,n in (('L1','C110','+3V3'),('L2','C112','+1V1'),('L3','C9','VCPU')): a=pad(b,ind,2); q=pad(b,c,1); wide(b,cu,n,'F',[(a[0],q[1]),q],1.0)
    # +5 V from the end of its area to the two regulators, on the back
    wide(b,cu,'+5V','B',[(201.7,59.5),(201.7,34.2)],2.0); some(b,cu,'+5V',[(x,y*.25) for y in range(222,240) for x in(201.05,201.7,202.35)],6)
    for c in('C109','C111'): q=pad(b,c,1); wide(b,cu,'+5V','F',[(201.0,q[1]),q],.9); some(b,cu,'+5V',[(x,q[1]+d) for x in(201.0,201.75) for d in(-.45,.45,0,-1,1)],3)
def fan(b,cu):
    jobs=[]; miss=[]; made=0
    for f in b.GetFootprints():
        name=f.GetFPIDAsString(); fine=any(k in name for k in FINE)
        for p in f.Pads():
            n=p.GetNetname()
            if n in A and p.GetAttribute()!=P.PAD_ATTRIB_PTH: jobs.append((0 if 'TQFP' in name else 1 if fine else 2,-HEAVY.get((f.GetReference(),p.GetNumber()),1),f,p,n,fine))
    for _,k,f,p,n,fine in sorted(jobs,key=lambda j:j[:2]):
        ref=f.GetReference(); edge=ref in('J1','J4'); c=xy(p.GetPosition()); s=xy(p.GetSize()); a=math.radians(p.GetOrientation().AsDegrees()); fc=xy(f.GetPosition()); lay=P.F_Cu if p.IsOnLayer(P.F_Cu) else P.B_Cu
        ax=(math.cos(a),-math.sin(a)) if s[0]>=s[1] else (math.sin(a),math.cos(a)); half=max(s)/2
        if (fc[0]-c[0])*ax[0]+(fc[1]-c[1])*ax[1]<0: ax=(-ax[0],-ax[1])
        if edge: ax=(0,-1)
        if 'TQFP' in f.GetFPIDAsString() and n=='+3V3': ax=(-ax[0],-ax[1])
        heavy=-k>1; d,h,w=(.5,.2,.2) if fine else (.7,.35,.8) if heavy else (.6,.3,.4); w=min(w,min(s)); area=A[n].buffer(-(d/2+.12)); own=Polygon()
        cand=[]
        for sg in ((1,) if fine or edge else (1,-1)):
            for r10 in range(0,46):
                for lat10 in range(-24,25):
                    r,lat=r10*.1,lat10*.1; q=half+.12+r if fine or edge else r
                    if not (fine or edge) and abs(lat)<min(s)/2+d/2+.05 and q<half+d/2+.05: continue      # not in the pad: solder would wick away
                    cand.append((r+abs(lat)*1.1,(c[0]+sg*ax[0]*q-ax[1]*lat,c[1]+sg*ax[1]*q+ax[0]*lat)))
        cand.sort(key=lambda t:t[0]); got=0
        for _,v in cand:
            pv=Point(v)
            if not area.contains(pv) or any(pv.distance(q)<h/2+r+.25 for q,r in cu.hole): continue
            if not cu.ok(pv.buffer(d/2),None,n): continue
            m=(c[0]+ax[0]*(half+.05),c[1]+ax[1]*(half+.05)) if fine or edge else None; pts=[c,m,v] if m else [c,v]
            if not cu.ok(LineString(pts).buffer(w/2),{lay},n): continue
            via(b,n,*v,d,h); track(b,n,'F' if lay==P.F_Cu else 'B',pts,w); cu.add(pv.buffer(d/2),None,n); cu.add(LineString(pts).buffer(w/2),{lay},n); cu.hole.append((pv,h/2)); made+=1; got+=1
            if got>=-k: break
        if not got: miss.append((ref,p.GetNumber(),n))
        elif got<-k: print('fewer vias than wanted at',ref,p.GetNumber(),got,'of',-k)
    print(made,'supply vias placed; left for the router:',len(miss),miss)
def pieces(g):                                               # polygons without holes
    out=[]
    for q in (g.geoms if hasattr(g,'geoms') else [g]):
        while q.interiors:
            i=Polygon(q.interiors[0]); x=(i.bounds[0]+i.bounds[2])/2; r=q.difference(box(x-.05,T-1,x+.05,i.bounds[1]+.1)); q=max(r.geoms,key=lambda z:z.area) if hasattr(r,'geoms') else r
        out.append(list(q.exterior.coords)[:-1])
    return out
POWER=['+5V','+2V5','VCCAUX','VCPU','+3V3','+1V1','HDMI_5V','PI_VSYS']; AWAKE=['VBAT','BAT']
def classes(path):                                           # wider tracks for supplies that the router has to finish
    import re
    s=open(path).read(); i=s.index('(class '); j=s.index('(circuit',i); head=s[i:j]; names=re.findall(r'"[^"]*"|[^\s()]+',head)[1:]; cls,nets=names[0],names[1:]; un=lambda q:q.strip('"')
    wide_=[q for q in nets if un(q) in POWER]; rest=[q for q in nets if un(q) not in POWER]; k=0; e=j-1
    depth=1; e=j
    while depth: depth+={'(':1,')':-1}.get(s[e],0); e+=1
    tail=s[j:e-1]; w=re.sub(r'\(width [\d.]+\)','(width 350)',tail); assert w!=tail
    s=s[:i]+f'(class {cls} '+' '.join(rest)+'\n      '+tail+')\n    (class supply '+' '.join(wide_)+'\n      '+w+')'+s[e:]; open(path,'w').write(s); print(len(rest),'signal nets,',len(wide_),'supply nets')
def rules(b):
    s=b.GetDesignSettings(); s.m_TrackMinWidth=mm(.15); s.m_MinClearance=mm(.15); s.m_ViasMinSize=mm(.5); s.m_MinThroughDrill=mm(.2); s.m_CopperEdgeClearance=mm(.2); s.m_MinResolvedSpokes=1
    c=s.m_NetSettings.m_DefaultNetClass; c.SetClearance(mm(.15)); c.SetTrackWidth(mm(.16)); c.SetViaDiameter(mm(.5)); c.SetViaDrill(mm(.2))
def planes(b,final):
    zone(b,'GND','G',[(E0,T),(E1,T),(E1,BOT),(E0,BOT)],0,solid=not final)
    for n,a in A.items():
        if n=='GND': continue
        if final and n=='+3V3': zone(b,n,'P',[(E0,T),(E1,T),(E1,BOT),(E0,BOT)],0); continue
        for pts in pieces(a): zone(b,n,'P',pts,1 if final else 0,solid=not final,clr=.3 if final else .2)
if sys.argv[1]=='prep':
    b=P.LoadBoard(PCB); assert not b.GetTracks(),'already routed: run tools/pcb_full.py first'
    b.SetCopperLayerCount(LAYERS); rules(b); b.SetLayerType(P.In1_Cu,P.LT_POWER); b.SetLayerType(L['P'],P.LT_POWER); cu=Copper(b); supplies(b,cu); fan(b,cu)
    P.SaveBoard(B+'powered.kicad_pcb',b); planes(b,False)
    k=P.ZONE(b); k.SetIsRuleArea(True); k.SetDoNotAllowVias(True); k.SetDoNotAllowTracks(False); k.SetDoNotAllowPads(False); k.SetDoNotAllowCopperPour(False); k.SetDoNotAllowFootprints(False)
    k.SetLayerSet(P.LSET.AllCuMask()); o=k.Outline(); o.NewOutline()      # no vias among the gold fingers
    for x,y in ((XL,124.2),(XR,124.2),(XR,YB),(XL,YB)): o.Append(mm(x),mm(y))
    b.Add(k); P.SaveBoard(B+'fordsn.kicad_pcb',b); print('DSN',P.ExportSpecctraDSN(b,B+'board.dsn')); classes(B+'board.dsn')
else:
    b=P.LoadBoard(B+'powered.kicad_pcb'); ses(b,sys.argv[2] if len(sys.argv)>2 else B+'board.ses'); rules(b); planes(b,True)
    zone(b,'GND','F',[(E0,T),(E1,T),(E1,BOT),(E0,BOT)],0); zone(b,'GND','B',[(E0,T),(E1,T),(E1,BOT),(E0,BOT)],0); P.ZONE_FILLER(b).Fill(b.Zones()); PCB=os.environ.get('RESULT',PCB); P.SaveBoard(PCB,b)
    pro=D+NAME+'.kicad_pro'; j=json.load(open(pro)); j.setdefault('board',{}).setdefault('design_settings',{}).setdefault('rules',{}).update(min_clearance=.15,min_track_width=.15,min_via_diameter=.5,min_through_hole_diameter=.2,min_copper_edge_clearance=.2,min_resolved_spokes=1)
    c=j.setdefault('net_settings',{}).setdefault('classes',[{'name':'Default'}])[0]; c.update(name='Default',clearance=.15,track_width=.16,via_diameter=.5,via_drill=.2); json.dump(j,open(pro,'w'),indent=2)
    b=P.LoadBoard(PCB); P.WriteDRCReport(b,B+'drc.txt',P.EDA_UNITS_MILLIMETRES,True); t=b.GetTracks(); print(len([x for x in t if x.GetClass()=='PCB_TRACK']),'tracks,',len([x for x in t if x.GetClass()=='PCB_VIA']),'vias')
    print(dict(collections.Counter(l.split(']')[0][1:] for l in open(B+'drc.txt') if l.startswith('['))))
