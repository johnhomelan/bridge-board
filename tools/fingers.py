# Card edge contacts: end them 0.8 mm short of the edge, so that a 45 degree bevel does not cut the gold, and open the solder mask as
# one window round them. Changes the board and the two footprints. Labels under 0.8 mm are made 0.8 mm high where they still fit.
import os,re,pcbnew as P
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))+'/full/kicad/'; B=R+'bridgeboard486.kicad_pcb'; b=P.LoadBoard(B); mm,F=P.ToMM,P.FromMM; GAP=.8
def shorten(f):
    n=0
    for p in f.Pads():
        s=p.GetSize(); y=mm(p.GetPos0().y)+mm(s.y)/2; cut=y+GAP                # local 0 is the board edge
        if cut>.001: p.SetSize(P.VECTOR2I(s.x,s.y-F(cut))); q=p.GetPos0(); p.SetPos0(P.VECTOR2I(q.x,q.y-F(cut/2))); p.SetDrawCoord() if hasattr(p,'SetDrawCoord') else p.SetPosition(f.GetPosition()+p.GetPos0()); n+=1
    return n
for r in 'J1','J4':
    f=b.FindFootprintByReference(r); assert f.GetOrientationDegrees()==0
    print(r,shorten(f),'contacts shortened')
    xs=[mm(p.GetPosition().x) for p in f.Pads()]
    groups=[[x for x in xs]] if r=='J1' else [[x for x in xs if x>237],[x for x in xs if x<237]]
    for g in groups:
        for l in P.F_Mask,P.B_Mask:
            s=P.PCB_SHAPE(b,P.SHAPE_T_RECT); s.SetStart(P.VECTOR2I(F(min(g)-1.4),F(126.0))); s.SetEnd(P.VECTOR2I(F(max(g)+1.4),F(135.3))); s.SetFilled(True); s.SetWidth(0); s.SetLayer(l); b.Add(s)
small=[]
for f in b.GetFootprints():
    for t in [f.Reference(),f.Value()]+[g for g in f.GraphicalItems() if g.GetClass()=='MTEXT']:
        if t.IsVisible() and t.GetLayer() in(P.F_SilkS,P.B_SilkS) and mm(t.GetTextHeight())<.8-1e-6: small.append((t.GetText(),round(mm(t.GetTextHeight()),2),round(mm(t.GetTextWidth()),2))); t.SetTextHeight(F(.8)); t.SetTextWidth(max(t.GetTextWidth(),F(.6))); t.SetTextThickness(F(.12))
print('labels enlarged:',small)
P.SaveBoard(B,b)
for n in 'Zorro_II_CardEdge','ISA_AT_CardEdge':
    f=P.FootprintLoad(R+'bridgeboard.pretty',n); shorten(f); P.FootprintSave(R+'bridgeboard.pretty',f)
