# Which tracks cross a gap between two supplies in the layer beneath them? The current that returns under a track must leave its way there and go round by the nearest
# capacitors. B.Cu lies 0.12 mm from the supply layer and has no other; In3 lies 0.43 mm from it and shares it with In1 on the far side. splits.py [board] [-v]
import sys,os,math,collections,pcbnew as P
from shapely.geometry import LineString,Point
from shapely.strtree import STRtree
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import necks
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); mm=P.ToMM; ZN=('+3V3','+5V','VCPU','+1V1')
def fast(n):
    import re
    if re.match(r'CLK50|P_CLK$|H_CLK|CK_|CPU_CLK|P_ADS|CPU_BRDY|CPU_RDY|SR_|VR_WE|VR_OE|ZS_(AS|FCS|DS|UDS|LDS)|PI_D|PI_CK|ISA_(IOW|IOR|MEMR|MEMW|SMEM|BCLK|BALE)',n): return 'clock or strobe'
    if re.match(r'L[AD]\d|LBE|P_[AD]\d|P_BE|VR_|LK_|PV_|HX_|CPU_|P_',n): return 'fast bus'
    return 'slow'
def crossings(b):
    from shapely.geometry import box
    A={n:necks.area(b,n).buffer(.36).buffer(-.36) for n in ZN}                # pin holes closed: they are not gaps
    out=[]
    for t in b.GetTracks():
        if t.GetClass()=='PCB_VIA' or t.GetLayer() not in(P.B_Cu,P.In3_Cu): continue
        a=(mm(t.GetStart().x),mm(t.GetStart().y)); z=(mm(t.GetEnd().x),mm(t.GetEnd().y)); L=math.dist(a,z)
        if L<.02: continue
        n=max(2,int(L/.05)+1); last=None
        for i in range(n+1):
            p=Point(a[0]+(z[0]-a[0])*i/n,a[1]+(z[1]-a[1])*i/n); on=next((k for k in ZN if A[k].contains(p)),None)
            if on is None: continue
            if last and on!=last[0]: out.append((t.GetNetname(),b.GetLayerName(t.GetLayer()),last[0],on,round(p.x,2),round(p.y,2)))
            last=(on,p)
        # a segment that begins or ends in the gap: joined below by position
        out.append((t.GetNetname(),b.GetLayerName(t.GetLayer()),'end',a,z,next((k for k in ZN if A[k].contains(Point(a))),None),next((k for k in ZN if A[k].contains(Point(z))),None)))
    C=[o for o in out if o[2]!='end']; E=collections.defaultdict(list)
    for o in out:
        if o[2]=='end':
            for p,q in((o[3],o[5]),(o[4],o[6])): E[o[0],o[1]].append((p,q,o[3],o[4]))
    # ends inside a gap: walk the chain of short pieces there
    for (n,l),v in E.items():
        g=[(o[3],o[4],o[5],o[6]) for o in out if o[2]=='end' and o[0]==n and o[1]==l]; seen=set()
        for i,(a,z,qa,qz) in enumerate(g):
            for p,q,other in((a,qa,qz),(z,qz,qa)):
                if q is None and other is not None:
                    stack=[(p,i)]; vis={i}
                    while stack:
                        c,j=stack.pop()
                        for k,(a2,z2,q2,r2) in enumerate(g):
                            if k in vis: continue
                            for s,e,qs,qe in((a2,z2,q2,r2),(z2,a2,r2,q2)):
                                if math.dist(s,c)<.02:
                                    vis.add(k)
                                    if qe is None: stack.append((e,k))
                                    elif qe!=other and frozenset((i,k)) not in seen: seen.add(frozenset((i,k))); C.append((n,l,other,qe,round(c[0],2),round(c[1],2)))
    return C
if __name__=='__main__':
    b=P.LoadBoard(next((a for a in sys.argv[1:] if a[0]!='-'),R+'/full/kicad/bridgeboard486.kicad_pcb')); C=crossings(b); T=collections.Counter((fast(c[0]),c[1],'/'.join(sorted(c[2:4]))) for c in C)
    for k,v in sorted(T.items()): print(v,*k,sep='\t')
    if '-v' in sys.argv:
        for c in sorted(C,key=lambda c:(fast(c[0]),c[1])):
            if fast(c[0])!='slow': print(*c)
