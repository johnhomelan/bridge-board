# Rebuilds nets of the routed board as circuits (3 mm pieces of track, vias, pins) and runs them in ngspice.
# si.py ring [board]      every memory net alone: ringing and settling, for weak and strong chips
# si.py cross [board]     strobes and clocks with every neighbour switching at once
import os,sys,math,json,collections,subprocess,tempfile,re
from multiprocessing import Pool
import pcbnew as P
HERE=os.path.dirname(os.path.abspath(__file__)); ROOT=os.path.dirname(os.path.dirname(HERE)); F=json.load(open(HERE+'/field.json')); mm=P.ToMM
LN={P.F_Cu:'F',P.In2_Cu:'In2',P.In3_Cu:'In3',P.B_Cu:'B'}; PIECE=3.0
class Board:
    def __init__(s,path):
        b=P.LoadBoard(path); s.tr=collections.defaultdict(list); s.via=collections.defaultdict(list); s.pad=collections.defaultdict(list)
        for t in b.GetTracks():
            n=t.GetNetname()
            if t.GetClass()=='PCB_VIA': s.via[n].append((mm(t.GetPosition().x),mm(t.GetPosition().y)))
            else: s.tr[n].append((LN[t.GetLayer()],mm(t.GetStart().x),mm(t.GetStart().y),mm(t.GetEnd().x),mm(t.GetEnd().y)))
        for f in b.GetFootprints():
            for p in f.Pads():
                q=p.GetBoundingBox(); th=p.GetAttribute()==P.PAD_ATTRIB_PTH; s.pad[p.GetNetname()].append((f.GetReference(),p.GetNumber(),[mm(v) for v in(q.GetX(),q.GetY(),q.GetRight(),q.GetBottom())],set(LN.values()) if th else {'F' if p.IsOnLayer(P.F_Cu) else 'B'}))
def graph(B,net):
    """pieces [(layer,(x,y),(x,y),node,node)], vias, pins {ref.pin: node}. Nodes are numbers; copper that touches shares one."""
    ids={}; up=[]
    def nid(l,x,y):
        k=(l,round(x,2),round(y,2))
        if k not in ids: ids[k]=len(up); up.append(len(up))
        return ids[k]
    def top(a):
        while up[a]!=a: a=up[a]
        return a
    pts=[(l,x,y) for l,x0,y0,x1,y1 in B.tr[net] for x,y in((x0,y0),(x1,y1))]+[(l,x,y) for x,y in B.via[net] for l in LN.values()]; pieces=[]; [nid(*q) for q in pts]
    for l,x0,y0,x1,y1 in B.tr[net]:
        L=math.dist((x0,y0),(x1,y1)); cut={0.0,1.0}
        if L<1e-4: continue
        for q,x,y in pts:
            if q!=l: continue
            u=((x-x0)*(x1-x0)+(y-y0)*(y1-y0))/L/L
            if 0<u<1 and math.dist((x,y),(x0+u*(x1-x0),y0+u*(y1-y0)))<.09: cut.add(u); up[top(nid(l,x,y))]=top(nid(l,x0+u*(x1-x0),y0+u*(y1-y0)))
        cut=sorted(cut)
        for a,c in zip(cut,cut[1:]):
            n=max(1,math.ceil((c-a)*L/PIECE)); 
            for i in range(n):
                u,v=a+(c-a)*i/n,a+(c-a)*(i+1)/n; p,q=(x0+u*(x1-x0),y0+u*(y1-y0)),(x0+v*(x1-x0),y0+v*(y1-y0))
                if math.dist(p,q)>1e-4: pieces.append([l,p,q,nid(l,*p),nid(l,*q)])
    for x,y in B.via[net]:                                   # copper that ends anywhere on a via's ring belongs to it
        for (l,u,v),i in list(ids.items()):
            if math.dist((x,y),(u,v))<.24: up[top(i)]=top(nid(l,x,y))
    pins={}
    for r,n,(a,c,d,e),ls in B.pad[net]:
        k=len(up); up.append(k); pins[f'{r}.{n}']=k
        for (l,x,y),i in list(ids.items()):
            if l in ls and a-.01<=x<=d+.01 and c-.01<=y<=e+.01: up[top(i)]=top(k)
    vias=[]
    for x,y in B.via[net]:
        nd=[ids[(l,round(x,2),round(y,2))] for l in LN.values()]; vias.append(nd)
    return [[l,p,q,top(a),top(c)] for l,p,q,a,c in pieces if top(a)!=top(c)],[[top(i) for i in v] for v in vias],{k:top(v) for k,v in pins.items()}
def part(ref):                                               # what a pin looks like: capacitance, clamp to ground, clamp to 3.3 V
    if ref in('U1','U2','U40','U41'): return 8e-12,1,1
    if ref in('U12','U13','U14','U15','U34','U35','U36','U37'): return 7e-12,0,0
    if ref=='U5': return 14e-12,1,1
    if ref[0]=='U': return 8e-12,1,0
    return .3e-12,0,0
def circuit(B,net,tag,drive,o,seg):
    pc,vi,pins=graph(B,net); N=lambda i:f'{tag}_{i}'
    for k,(l,p,q,a,c) in enumerate(pc):
        L=math.dist(p,q)*1e-3; C_,L_=F[l]; o+=[f'L{tag}_{k} {N(a)} {N(c)} {L_*L:.5g}',f'C{tag}a{k} {N(a)} 0 {C_*L/2:.5g}',f'C{tag}b{k} {N(c)} 0 {C_*L/2:.5g}']; seg.append((f'{tag}_{k}',l,p,q,N(a),N(c),L))
    for k,v in enumerate(vi):
        for j in range(3): 
            if v[j]!=v[j+1]: o.append(f'Lv{tag}_{k}{j} {N(v[j])} {N(v[j+1])} .35n')
        o.append(f'Cv{tag}_{k} {N(v[1])} 0 .4p')
    for r,n in pins.items():
        c,g,h=part(r.split('.')[0]); o.append(f"C{tag}p{r.replace('.','_')} {N(n)} 0 {c:.3g}")
        if g: o.append(f"D{tag}g{r.replace('.','_')} 0 {N(n)} clamp")
        if h: o.append(f"D{tag}h{r.replace('.','_')} {N(n)} vdd clamp")
        o.append(f"Rl{tag}{r.replace('.','_')} {N(n)} 0 1meg")
    return pins,N
T0,HALF=2e-9,30e-9
def pulse(o,name,node,R,tr,inv=False,hold=None):
    a,z=(3.3,0) if inv else (0,3.3)
    if hold is not None: o.append(f'V{name} {name}_s 0 {hold}')
    else: o.append(f'V{name} {name}_s 0 PWL(0 {a} {T0} {a} {T0+tr} {z} {T0+HALF} {z} {T0+HALF+tr} {a})')
    o.append(f'R{name} {name}_s {node} {R}')
def spice(o,watch):
    d=tempfile.mkdtemp(); f=d+'/a.cir'; out=d+'/o.txt'
    open(f,'w').write('* net\n'+'\n'.join(o)+f"\nVdd vdd 0 3.3\n.model clamp D(IS=1e-14 RS=6 N=1.05)\n.option method=gear reltol=2e-3\n.control\nset wr_singlescale\ntran 25p {T0+2*HALF} 0 25p\nwrdata {out} {' '.join('v(%s)'%w for w in watch)}\nquit\n.endc\n.end\n")
    r=subprocess.run(['ngspice','-b',f],capture_output=True,text=True)
    if not os.path.exists(out): raise SystemExit(r.stdout[-1500:]+r.stderr[-1500:])
    rows=[list(map(float,l.split())) for l in open(out) if l.strip() and l.split()[0][0] in '0123456789']; subprocess.run(['rm','-r',d]); return rows
HI,LO=2.0,.8
def judge(rows,k,tr):
    """for one pin: worst settling (from the middle of the driver's edge to the last time the level is not valid), over- and undershoot, returns through the threshold band"""
    s=[]; back=0
    for t0,up in((T0,True),(T0+HALF,False)):
        w=[(r[0],r[k]) for r in rows if t0<=r[0]<t0+HALF-1e-10]; last=t0; inside=False
        for t,v in w:
            bad=v<HI if up else v>LO
            if bad:
                last=t; 
                if inside: back=max(back,(HI-v) if up else (v-LO))
            else: inside=True
        s.append((last-t0-tr/2)*1e9)
    v=[r[k] for r in rows]; return max(s),max(v)-3.3,-min(v),back
BUF=lambda r:r in('U8','U9','U10','U11','U33')
STR={'buffer':{'strong':(12,.8e-9),'normal':(20,1.2e-9),'weak':(38,2.2e-9)},'sram':{'strong':(18,.9e-9),'normal':(28,1.3e-9),'weak':(45,2e-9)},'fpga':{'strong':(25,.7e-9),'normal':(40,1e-9),'weak':(60,1.6e-9)}}
kind=lambda r:'fpga' if r in('U1','U2','U40','U41') else 'buffer' if BUF(r) else 'sram'
def one(job):
    B,net,drv,st,extra=job; o=[]; pins,N=circuit(B,net,'n',None,o,[]); R,tr=STR[kind(drv.split('.')[0])][st]; R+=extra; pulse(o,'drv',N(pins[drv]),R,tr); rx=[p for p in pins if p!=drv and p[0]=='U']; rows=spice(o,[N(pins[p]) for p in rx])
    return net,drv,st,extra,{p:judge(rows,i+1,tr) for i,p in enumerate(rx)}
def memnets(B): return [n for n in B.tr if re.fullmatch(r'L[AD]\d+|LBE\d_n|SR_\w+',n) and sum(p[0][0]=='U' for p in B.pad[n])>2]
def jobs(B,extra=0,fx=0):
    J=[]
    for n in memnets(B):
        us=[f'{r}.{q}' for r,q,_,_ in B.pad[n] if r[0]=='U']; g=lambda *k:[u for u in us if u.split('.')[0] in k]
        if n[:2]=='LD': d=[(x,extra) for x in g('U10','U11')]+[(x,0) for x in g('U41')]+[(x,0) for x in g('U12','U13','U14','U15','U34','U35','U36','U37')]
        elif n[:3]=='SR_' and n[3:5]!='CE': d=[(x,fx) for x in g('U1')]
        elif n[:5]=='SR_CE': d=[(x,0) for x in g('U33')]
        else: d=[(x,extra) for x in g('U8','U9')]
        J+=[(B,n,x,st,e) for x,e in d for st in('strong','normal','weak')]
    return J
def table(res):
    G=collections.defaultdict(list)
    for net,drv,st,ex,m in res:
        g='address' if net[:2]=='LA' else 'byte select' if net[:3]=='LBE' else 'WE#, OE#' if net in('SR_WE_n','SR_OE_n') else 'chip select' if net[:3]=='SR_' else 'data, written' if BUF(drv.split('.')[0]) else 'data, read'
        for p,(s,ov,un,bk) in m.items(): G[g+(' > FPGA' if p.split('.')[0]=='U1' else ''),st].append((s,ov,un,bk,net,p))
    print(f'{"":20} {"chips":7} {"settled after":>14} {"overshoot":>10} {"below ground":>13} {"dips back by":>13}   worst')
    for k in sorted(G): v=G[k]; w=max(v); d=max(v,key=lambda q:q[3]); print(f'{k[0]:20} {k[1]:7} {w[0]:11.1f} ns {max(q[1] for q in v):8.2f} V {max(q[2] for q in v):11.2f} V {d[3]:11.2f} V   {w[4]} at {w[5]}'+(f', dip {d[4]} at {d[5]}' if d[3]>.02 else ''))
def linear(o,watch,h=25e-12):
    """The same circuit without the clamp diodes, solved with the trapezoidal rule: quick for many coupled nets."""
    import numpy as np; from scipy.sparse import coo_matrix; from scipy.sparse.linalg import splu
    U=dict(p=1e-12,n=1e-9,m=1e-3,k=1e3,meg=1e6); val=lambda x: float(x) if re.fullmatch(r'[-+.\deE]+',x) else float(re.match(r'[-+.\d]+',x)[0])*U[re.sub(r'[-+.\d]+','',x)]
    nd={'0':-1}; node=lambda n: nd.setdefault(n,len(nd)-1); ind={}; src=[]; el=[]
    for l in o:
        w=l.split()
        if w[0][0] in 'RCL': el.append((w[0][0],w[0],node(w[1]),node(w[2]),val(w[3])))
        elif w[0][0]=='V': src.append((node(w[1]),l))
    for e in el:
        if e[0]=='L': ind[e[1]]=(len(ind),e[4])
    n=len(nd)-1; m=len(ind); N=n+m+len(src); g=[];c=[]
    def two(t,a,b,v): t+=[(i,j,x) for i,j,x in((a,a,v),(b,b,v),(a,b,-v),(b,a,-v)) if i>=0 and j>=0]
    for t,k,a,b,v in el:
        if t=='R': two(g,a,b,1/v)
        elif t=='C': two(c,a,b,v)
        else:
            q=n+ind[k][0]; c.append((q,q,-v)); g.append((q,q,-.002)); g+=[(i,j,x) for i,j,x in((a,q,1),(b,q,-1),(q,a,1),(q,b,-1)) if i>=0 and j>=0]
    for l in o:
        w=l.split()
        if w[0][0]=='K': p,q=ind[w[1]],ind[w[2]]; x=float(w[3])*math.sqrt(p[1]*q[1]); c+=[(n+p[0],n+q[0],-x),(n+q[0],n+p[0],-x)]
    f=[]
    for k,(a,l) in enumerate(src):
        g+=[(a,n+m+k,1),(n+m+k,a,1)]; z=re.search(r'PWL\((.*)\)',l); z=[float(x) for x in z[1].split()] if z else [0,float(l.split()[3])]; f.append((z[0::2],z[1::2]))
    M=lambda t: coo_matrix(([x[2] for x in t],([x[0] for x in t],[x[1] for x in t])),(N,N)).tocsc()
    G,C=M(g),M(c); G=G+coo_matrix(([1e-9]*n,(range(n),range(n))),(N,N)).tocsc(); b=lambda t: np.concatenate([np.zeros(n+m),[np.interp(t,*q) for q in f]]); x=splu(G).solve(b(0)); lu=splu(G+2/h*C); R=(2/h*C-G).tocsr(); rows=[]; at=[nd[w] for w in watch]; t=0; prev=b(0)
    while t<T0+HALF-h:
        t+=h; now=b(t); x=lu.solve(R@x+now+prev); prev=now; rows.append([t]+[x[i] for i in at])
    return rows
def interp(key,s_):                                            # mutual C and L per metre at a sideways distance
    t=sorted((float(k.split('/')[2]),v) for k,v in F.items() if k.startswith(key+'/'))
    if s_<=t[0][0]: return t[0][1]
    for (a,u),(c,v) in zip(t,t[1:]):
        if s_<=c: f=(s_-a)/(c-a); return [u[0]*(1-f)+v[0]*f,u[1]*(1-f)+v[1]*f]
    return None
def near(p,q):                                               # sideways distance, shared length (mm) and sign of two nearly parallel pieces
    (ax,ay),(bx,by)=p[2],p[3]; (cx,cy),(dx,dy)=q[2],q[3]; L=math.dist(p[2],p[3]); M=math.dist(q[2],q[3]); ux,uy=(bx-ax)/L,(by-ay)/L; c=((dx-cx)*ux+(dy-cy)*uy)/M
    if abs(c)<.95: return None
    t=sorted(((cx-ax)*ux+(cy-ay)*uy,(dx-ax)*ux+(dy-ay)*uy)); ov=min(L,t[1])-max(0,t[0]); s_=abs(-((cx+dx)/2-ax)*uy+((cy+dy)/2-ay)*ux)
    return (s_,ov,1 if c>0 else -1) if ov>.05 else None
def pairkey(a,c): return f'{a}/{a}' if a==c else 'In2/In3' if {a,c}=={'In2','In3'} else None
def cross(B,vic,held,st='normal',limit=14):
    """the victim held still while its neighbours all switch at once: the largest disturbance at its receivers"""
    pc=[('v',l,p,q) for l,p,q,_,_ in graph(B,vic)[0]]; tot=collections.Counter()
    for n in B.tr:
        if n==vic or n in('GND','+3V3','+5V','+1V1','VCPU','VCCAUX','+2V5'): continue
        for l,x0,y0,x1,y1 in B.tr[n]:
            if math.dist((x0,y0),(x1,y1))<.3: continue
            for v in pc:
                k=pairkey(v[1],l)
                if not k or min(x0,x1)>max(v[2][0],v[3][0])+1.3 or max(x0,x1)<min(v[2][0],v[3][0])-1.3 or min(y0,y1)>max(v[2][1],v[3][1])+1.3 or max(y0,y1)<min(v[2][1],v[3][1])-1.3: continue
                w=near(v,('a',l,(x0,y0),(x1,y1)))
                if w and w[0]<1.2: m=interp(k,w[0]); tot[n]+=w[1]*(m[1]/F[l][1] if m else 0)
    ag=[n for n,x in tot.most_common(limit) if x>1.0]; o=[]; seg=[]; pins,N=circuit(B,vic,'v',None,o,seg); us=lambda n:[f'{r}.{q}' for r,q,_,_ in B.pad[n] if r[0]=='U']
    order={'SR':('U1',),'P_':('U5',),'LA':('U8','U9'),'LB':('U9','U8'),'LD':('U12','U13'),'ZS':('U16',)}
    def drv(n):
        c=[u for u in us(n) if u.split('.')[0] in order.get(n[:2],())]; src=[u for u in us(n) if u.split('.')[0] in('U1','U2')]; return (c or src or us(n) or [f'{B.pad[n][0][0]}.{B.pad[n][0][1]}'])[0]
    RS={'P_CLK':'R35.2','H_CLK':'R118.2','CLK50_Z':'R116.2','CLK50_V':'R117.2'}; d=RS.get(vic) or drv(vic); pulse(o,'vd',N(pins[d]),73 if vic in RS else 40,1e-9,hold=3.3 if held else 0)
    for i,n in enumerate(ag): p,M=circuit(B,n,f'a{i}',None,o,seg); dd=drv(n); R,tr=STR[kind(dd.split('.')[0])][st]; pulse(o,f'ad{i}',M(p[dd]),R,tr,inv=False)
    kn=0
    for i in range(len(seg)):
        for j in range(i+1,len(seg)):
            a,c=seg[i],seg[j]
            if a[0].split('_')[0]==c[0].split('_')[0]: continue
            k=pairkey(a[1],c[1])
            if not k or abs(a[2][0]-c[2][0])>7.5 or abs(a[2][1]-c[2][1])>7.5: continue
            w=near(a,c)
            if not w or w[0]>=1.2: continue
            m=interp(k,w[0])
            if not m: continue
            ov=w[1]*1e-3; x,y=(c[4],c[5]) if w[2]>0 else (c[5],c[4]); kk=m[1]*ov/math.sqrt(F[a[1]][1]*a[6]*F[c[1]][1]*c[6])*.98; kn+=1; o+=[f'K{kn} L{a[0]} L{c[0]} {w[2]*kk:.4f}',f'Cm{kn}a {a[4]} {x} {m[0]*ov/2:.4g}',f'Cm{kn}b {a[5]} {y} {m[0]*ov/2:.4g}']
    rx=[p for p in pins if p!=d and p[0]=='U'] or [p for p in pins if p!=d]; rows=linear(o,[N(pins[p]) for p in rx]); out={}
    for i,p in enumerate(rx): v=[r[i+1] for r in rows]; out[p]=round(max(max(v),0)*1000) if not held else round((3.3-min(v))*1000)
    return vic,held,ag,out
if __name__=='__main__':
    B=Board(sys.argv[2] if len(sys.argv)>2 and sys.argv[2]!='-' else ROOT+'/full/kicad/bridgeboard486.kicad_pcb')
    if sys.argv[1]=='ring':
        ex=float(sys.argv[3]) if len(sys.argv)>3 else 0; fx=float(sys.argv[4]) if len(sys.argv)>4 else 0
        with Pool(2) as p: res=p.map(one,jobs(B,ex,fx),chunksize=4)
        print(len(res),'runs'); table(res); json.dump(res,open(os.environ.get('SAVE','/tmp/si.json'),'w'))
    if sys.argv[1]=='cross':
        for v in ('SR_WE_n','SR_OE_n','P_CLK','H_CLK','CLK50_Z','CLK50_V','VR_WE_n','VR_OE_n','ZS_FCS_n','V_SEL','V_OK','CLK50_C','CLK50_B','PI_CLK','LK_CB0','CPU_BRDY_n','P_ADS_n','ZS_AS_n','ISA_IOW_n','ISA_MEMW_n'):
            if v not in B.tr: continue
            for st in('normal','strong'):
                r=[cross(B,v,h,st) for h in(0,1)]; print(f'{v:11} {st:7} pushed up {max(r[0][3].values())/1000:.2f} V, pulled down {max(r[1][3].values())/1000:.2f} V   neighbours: '+' '.join(r[0][2][:7]),flush=True)
