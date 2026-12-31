# Does the placement list put every part where the copper wants it? Takes each part fresh from the library, turns and mirrors it by the list alone, and looks for every pad in the
# solder paste and copper of the board. Then draws both sides with pin 1 in red: full/fab/bridgeboard486-assembly.pdf. placecheck.py
import os,csv,math,pcbnew as P; from reportlab.pdfgen import canvas
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))+'/full/'; m=P.ToMM; b=P.LoadBoard(R+'kicad/bridgeboard486.kicad_pcb'); K=72/25.4; bad=n=np_=0
rows=list(csv.DictReader(open(R+'fab/bridgeboard486-placement.csv'))); one={}
for r in rows:
    f=b.FindFootprintByReference(r['Designator']); lib=str(f.GetFPID().GetLibNickname()); g=P.FootprintLoad(R+'kicad/bridgeboard.pretty' if lib=='bridgeboard' else '/usr/share/kicad/footprints/'+lib+'.pretty',str(f.GetFPID().GetLibItemName()))
    x,y,a=float(r['Mid X (mm)']),-float(r['Mid Y (mm)']),math.radians(float(r['Rotation'])); back=r['Layer']=='bottom'; want=[(p.GetNumber(),m(p.GetPosition().x),m(p.GetPosition().y)) for p in f.Pads()]; assert back==f.IsFlipped()
    for p in g.Pads():
        u,v=m(p.GetPos0().x),m(p.GetPos0().y); c,s=math.cos(a),math.sin(a)
        if back: v=-v                                        # KiCad's list: a part on the back is turned over top to bottom, then turned as seen from the top
        X,Y=x+u*c+v*s,y-u*s+v*c; n+=1
        if not any(k==p.GetNumber() and math.dist((X,Y),q)<.02 for k,*q in want): bad+=1; print('OFF',r['Designator'],p.GetNumber(),(round(X,2),round(Y,2)),[q for k,*q in want if k==p.GetNumber()][:2]) if bad<12 else None
        if p.GetNumber()=='1' and r['Designator'] not in one: one[r['Designator']]=(X,Y)
print(len(rows),'parts,',n,'pads from the placement list,',bad,'not where the board has them')
W,H=420,164; c=canvas.Canvas(R+'fab/bridgeboard486-assembly.pdf',pagesize=(W*K,H*K)); c.setTitle('A2000 486 bridgeboard, assembly'); c.setAuthor('John Brown'); fit={r['Designator'] for r in rows}
for back in(False,True):
    S=1.36; ox,oy=10,138; X=lambda x:(ox+((344.53-x) if back else (x-50.27))*S)*K if S*294.3<W-15 else (ox+((344.53-x) if back else (x-50.27))*1.35)*K; Y=lambda y:(H-8-(y-29)*S+0)*K
    c.setFont('Helvetica-Bold',8); c.drawString(10*K,(H-5)*K,('BACK, seen from the back' if back else 'FRONT')+'. Red = pin 1 (cathode of diodes and LEDs, pin 1 of all others). Grey = not fitted by the assembler')
    for d in b.GetDrawings():
        if d.GetLayer()==P.Edge_Cuts: c.setLineWidth(.6); c.line(X(m(d.GetStart().x)),Y(m(d.GetStart().y)),X(m(d.GetEnd().x)),Y(m(d.GetEnd().y)))
    for f in b.GetFootprints():
        r=f.GetReference()
        if f.IsFlipped()!=back or r in('J1','J4','H1','H2'): continue
        q=[g.GetBoundingBox() for g in f.GraphicalItems() if g.GetLayer()==(P.B_Fab if back else P.F_Fab) and g.GetClass()=='MGRAPHIC'] or [f.GetBoundingBox(False,False)]
        x0,y0,x1,y1=min(m(z.GetX()) for z in q),min(m(z.GetY()) for z in q),max(m(z.GetRight()) for z in q),max(m(z.GetBottom()) for z in q); l=min(X(x0),X(x1)); w=abs(X(x1)-X(x0)); h=(y1-y0)*S*K
        c.setLineWidth(.35); c.setFillGray(1 if r in fit else .85); c.rect(l,Y(y1),w,h,fill=1); c.setFillGray(0); s=max(2.6,min(7,w/len(r)*1.5,h*.8)) if w>=h else max(2.6,min(7,h/len(r)*1.5,w*.8)); c.setFont('Helvetica',s)
        if w>=h: c.drawCentredString(l+w/2,Y((y0+y1)/2)-s*.35,r)
        else: c.saveState(); c.translate(l+w/2+s*.35,Y((y0+y1)/2)); c.rotate(90); c.drawCentredString(0,0,r); c.restoreState()
        if r in one and r[0] not in 'RCL' or r in('X1','X2'): c.setFillColorRGB(.85,0,0); c.circle(X(one[r][0]),Y(one[r][1]),1.6,stroke=0,fill=1)
    c.showPage()
c.save()
