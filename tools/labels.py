# Puts every part number where it can be read: beside its part, clear of pads, of other labels and of other parts. labels.py board.kicad_pcb
import sys,os,math,collections
import pcbnew as P
from shapely.geometry import box
from shapely.strtree import STRtree
PATH=sys.argv[1]; b=P.LoadBoard(PATH); mm=P.ToMM; V=lambda x,y:P.VECTOR2I(P.FromMM(x),P.FromMM(y))
bb=lambda q,m=0:box(mm(q.GetX())-m,mm(q.GetY())-m,mm(q.GetRight())+m,mm(q.GetBottom())+m)
OLD=('5V 486 ONLY','5V 486','5V CPU','CLOCK X2','JTAG BRIDGE FPGA','JP3 FITTED = 5V 486 ONLY')
WORDS={'JP4':'JP4 = CLOCK X2','J5':'JTAG CPU FPGA','J6':'J6 = JTAG BRIDGE','J9':'J9 = JTAG ZORRO VIDEO','JP6':'JP6 = ZORRO II','J7':'SPEAKER','SW1':'RELOAD CPU FPGA','SW2':'RELOAD BRIDGE','TP1':'1.1V','TP2':'2.5V','TP3':'486 V','TP4':'GND','TP5':'GND','TP6':'3.3V','J10':'J10 BENCH 5V, SQUARE = +','D1':'486 RUNS','D2':'3.3V','D3':'CONFIGURED','D4':'486 AT 5V'}
F=[f for f in b.GetFootprints()]; edge=box(50.27+.3,29.3,344.53-.3,124.4)
for back in(False,True):
    lay=P.B_SilkS if back else P.F_SilkS; cu=P.B_Cu if back else P.F_Cu
    holes=STRtree([bb(t.GetBoundingBox()) for t in b.GetTracks() if t.GetClass()=='PCB_VIA'])
    pads=[bb(p.GetBoundingBox(),.12) for f in F for p in f.Pads() if p.IsOnLayer(cu) or p.GetAttribute()==P.PAD_ATTRIB_PTH]; pt=STRtree(pads)
    body={}; lines=[]
    for f in F:
        if f.IsFlipped()!=back: continue
        q=[g.GetBoundingBox() for g in f.GraphicalItems() if g.GetLayer() in(P.F_CrtYd,P.B_CrtYd)] or [p.GetBoundingBox() for p in f.Pads()]; body[f.GetReference()]=box(min(mm(z.GetX()) for z in q),min(mm(z.GetY()) for z in q),max(mm(z.GetRight()) for z in q),max(mm(z.GetBottom()) for z in q))
        for g in f.GraphicalItems():
            if g.GetLayer()==lay and g.GetClass()=='MGRAPHIC' : lines.append(bb(g.GetBoundingBox(),.05)) if min(g.GetBoundingBox().GetWidth(),g.GetBoundingBox().GetHeight())<P.FromMM(.4) else None
            elif g.GetLayer()==lay and g.GetClass()=='MTEXT': lines.append(bb(g.GetBoundingBox()))
    lt=STRtree(lines) if lines else None; names=list(body); bt=STRtree([body[n] for n in names]); free=[bb(d.GetBoundingBox(),.1) for d in b.GetDrawings() if d.GetLayer()==lay]; placed={}
    def size(n,h): return .95*h*len(n)+.2*h, h*1.45            # width and height of the text
    def cands(n):
        B_=body[n]; x0,y0,x1,y1=B_.bounds; cx,cy=(x0+x1)/2,(y0+y1)/2; big=min(x1-x0,y1-y0)>5.5
        for h in ((1.0,.8) if big else (.8,.7,.6)):
            w,t=size(n,h)
            if big and n[0]!='J': yield 0+(.8-h)*2,(cx,cy),0,h
            for a,(W,H) in((0,(w,t)),(90,(t,w))):
                for gap in(.1,.5,1.0,1.8,2.8):
                    for u in(0,-.25,.25,-.5,.5,-.8,.8):
                        for x,y in((cx+u*(x1-x0+W)*.6,y0-H/2-gap),(cx+u*(x1-x0+W)*.6,y1+H/2+gap),(x0-W/2-gap,cy+u*(y1-y0+H)*.6),(x1+W/2+gap,cy+u*(y1-y0+H)*.6)): yield .3+gap*1.2+abs(u)*.7+(.8-h)*6+(.25 if a else 0),(x,y),a,h
    def cost(n,c,p,a,h):
        w,t=size(n,h); W,H=(w,t) if a==0 else (t,w); r=box(p[0]-W/2,p[1]-H/2,p[0]+W/2,p[1]+H/2); k=c
        if not edge.contains(r): return 1e6,r
        k+=1000*sum(r.intersects(pads[i]) for i in pt.query(r)); k+=500*sum(r.intersects(q) for q in free)
        for i in bt.query(r):
            if names[i]!=n and r.intersects(body[names[i]]): k+=3+20*r.intersection(body[names[i]]).area/r.area
        if lt: k+=2*sum(r.intersects(lines[i]) for i in lt.query(r) )
        k+=.6*len(holes.query(r,predicate='intersects'))       # a hole through a letter makes it hard to read
        k+=sum(400 for m,(q,_) in placed.items() if m!=n and r.intersects(q)); return k,r
    C={n:sorted(cands(n),key=lambda z:z[0]) for n in body}
    def best(n):
        o=None
        for c in C[n]:
            if o and c[0]>=o[0]: break
            k,r=cost(n,*c)
            if o is None or k<o[0]: o=(k,r,c)
        return o
    for turn in range(10):
        change=0
        for n in sorted(body,key=lambda n:-body[n].area):
            k,r,c=best(n)
            if n not in placed or placed[n][1]!=c: change+=1
            placed[n]=(r,c)
        if not change: break
    hid=[]
    for f in F:
        n=f.GetReference()
        if n not in placed: continue
        r,(c,p,a,h)=placed[n]; k,_=cost(n,c,p,a,h); t=f.Reference(); t.SetVisible(True); t.SetTextSize(V(h,h)); t.SetTextThickness(P.FromMM(.15*h)); t.SetHorizJustify(P.GR_TEXT_H_ALIGN_CENTER); t.SetVertJustify(P.GR_TEXT_V_ALIGN_CENTER); t.SetKeepUpright(True); t.SetTextAngleDegrees((a-f.GetOrientationDegrees())%180); t.SetPosition(V(*p))
        if k>=400: hid.append((n,round(k)))
    if not back:                                             # and in words, what the jumpers and sockets are for
        for d in list(b.GetDrawings()):
            if hasattr(d,'GetText') and (d.GetText() in WORDS.values() or d.GetText() in OLD): b.Delete(d)
        for n,w in WORDS.items():
            o=None; C[w]=None
            for h in(.9,.8,.7):
                W0,t_=.95*h*len(w)+.2*h,h*1.45; x0,y0,x1,y1=body[n].bounds; cx,cy=(x0+x1)/2,(y0+y1)/2
                for a,(W,H) in((0,(W0,t_)),(90,(t_,W0))):
                    for gap in(.2,.8,1.6,2.6,4,6,8,10):
                        for u in(0,-.3,.3,-.7,.7,-1,1):
                            for x,y in((cx+u*(x1-x0+W)*.5,y0-H/2-gap),(cx+u*(x1-x0+W)*.5,y1+H/2+gap),(x0-W/2-gap,cy+u*(y1-y0+H)*.5),(x1+W/2+gap,cy+u*(y1-y0+H)*.5)):
                                r=box(x-W/2,y-H/2,x+W/2,y+H/2); k=gap+abs(u)+(.9-h)*5+(.5 if a else 0)
                                if not edge.contains(r) or len(pt.query(r,predicate='intersects')) or any(names[i]!=n and r.intersects(body[names[i]]) for i in bt.query(r)) or any(r.intersects(q[0]) for q in placed.values()) or any(r.intersects(q) for q in free): continue
                                if o is None or k<o[0]: o=(k,x,y,a,h,r)
            if not o: print('no room for',w); continue
            t=P.PCB_TEXT(b); t.SetText(w); t.SetLayer(lay); t.SetTextSize(V(o[4],o[4])); t.SetTextThickness(P.FromMM(.15*o[4])); t.SetPosition(V(o[1],o[2])); t.SetTextAngleDegrees(o[3]); b.Add(t); free.append(o[5])
    print('back' if back else 'front',len(placed),'labels; sizes',dict(collections.Counter(v[1][3] for v in placed.values())),'; still in trouble:',hid)
t=P.PCB_TEXT(b); t.SetText('JP3 FITTED = 5V 486 ONLY'); t.SetLayer(P.F_SilkS); t.SetTextSize(V(1,1)); t.SetTextThickness(P.FromMM(.15)); t.SetPosition(V(308,114)); b.Add(t)   # no room beside JP3
P.SaveBoard(PATH,b)
