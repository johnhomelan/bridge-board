# Adds copper and vias where the card's whole supply comes in: the +5 V fingers. edge5v.py board.kicad_pcb
import os,sys
os.environ.setdefault('LAYERS','6'); PATH=sys.argv[1]; HERE=os.path.dirname(os.path.abspath(__file__)); R_=open(HERE+'/route_full.py').read(); __file__=HERE+'/route_full.py'; exec(R_[:R_.index("\nif sys.argv[1]=='prep'")])
b=P.LoadBoard(PATH); cu=Copper(b)
for t in b.GetTracks():
    if t.GetClass()=='PCB_VIA': cu.add(Point(xy(t.GetPosition())).buffer(P.ToMM(t.GetWidth())/2),None,t.GetNetname()); cu.hole.append((Point(xy(t.GetPosition())),P.ToMM(t.GetDrillValue())/2))
    else: cu.add(LineString([xy(t.GetStart()),xy(t.GetEnd())]).buffer(P.ToMM(t.GetWidth())/2),{t.GetLayer()},t.GetNetname())
seen=set()
for f in b.GetFootprints():
    if f.GetReference() not in('J1','J4'): continue
    for p in f.Pads():
        if p.GetNetname()!='+5V' : continue
        x,_=xy(p.GetPosition()); l=P.F_Cu if p.IsOnLayer(P.F_Cu) else P.B_Cu; made=0
        for y in (123.95,123.3,122.6,121.9,121.2,120.5,119.8):
            for dx in (0,-.7,.7,-1.2,1.2):
                v=Point(x+dx,y); s=LineString([(x,125.5),(x,y),(x+dx,y)] if dx else [(x,125.5),(x,y)]).buffer(.3)
                if made<4 and all(v.distance(q)>=.15+r+.25 for q,r in cu.hole) and cu.ok(v.buffer(.3),None,'+5V',.155) and cu.ok(s,{l},'+5V',.155):
                    via(b,'+5V',x+dx,y,.6,.3); track(b,'+5V','F' if l==P.F_Cu else 'B',[(x,125.5),(x,y)]+([(x+dx,y)] if dx else []),.6); cu.add(v.buffer(.3),None,'+5V'); cu.add(s,{l},'+5V'); cu.hole.append((v,.15)); made+=1
        print(f.GetReference(),p.GetNumber(),'extra vias',made)
P.ZONE_FILLER(b).Fill(b.Zones()); P.SaveBoard(PATH,b)
