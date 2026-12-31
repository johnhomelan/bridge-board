# One A4 sheet with the card at its real size, in two pieces to cut out and join, to try the fit in a real machine: full/kicad/bridgeboard486-fit-template.pdf
# Dashed red: rear edge and bracket holes as in Commodore's drawing of a Zorro III card with ISA contacts (The Zorro III Bus Specification, 7.2).
import os,sys,pcbnew as P
from reportlab.pdfgen import canvas
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))+'/full/kicad/'; m=P.ToMM; K=72/25.4
b=P.LoadBoard(R+'bridgeboard486.kicad_pcb'); OUT=sys.argv[1] if len(sys.argv)>1 else R+'bridgeboard486-fit-template.pdf'
X0,X1,Y0,Y1=50.27,344.53,29.0,135.0; CUT=183.6; TAB=10     # the joint lies in the notch between the Zorro and the ISA contacts
c=canvas.Canvas(OUT,pagesize=(210*K,297*K)); c.setTitle('A2000 486 bridgeboard, fit template 1:1'); c.setAuthor('John Brown'); c.setViewerPreference('PrintScaling','None')
edge=[]
for d in b.GetDrawings():
    if d.GetLayer()==P.Edge_Cuts: edge.append(((m(d.GetStart().x),m(d.GetStart().y)),(m(d.GetEnd().x),m(d.GetEnd().y))))
poly=[edge[0][0]]; left=list(edge)
while left:
    for e in left:
        for p,q in(e,e[::-1]):
            if abs(p[0]-poly[-1][0])+abs(p[1]-poly[-1][1])<.01: poly.append(q); left.remove(e); break
        else: continue
        break
    else: raise SystemExit('outline is not closed')
BIG={'U5':'486 in its socket','U39':'Pico 2','BT1':'battery','J8':'HDMI','U1':'CPU FPGA','U2':'bridge FPGA','U40':'Zorro FPGA','U41':'video FPGA'}
def body(f):
    for lay in(P.F_Fab,P.F_CrtYd):
        q=[g.GetBoundingBox() for g in f.GraphicalItems() if g.GetLayer()==lay and g.GetClass()=='MGRAPHIC']
        if q: return min(m(z.GetX()) for z in q),min(m(z.GetY()) for z in q),max(m(z.GetRight()) for z in q),max(m(z.GetBottom()) for z in q)
def piece(ox,oy,a,z):                                        # ox,oy: where board point (X0 or CUT, Y0) goes, mm from the top left of the sheet; shows board x from a to z
    X=lambda x:(ox+x-a)*K; Y=lambda y:(297-oy-(y-Y0))*K
    c.saveState(); p=c.beginPath(); p.rect(X(a)-(K if a==X0 else .3),Y(Y1)-K,(z-a+(1 if a==X0 else 6))*K,(Y1-Y0+2)*K); c.clipPath(p,stroke=0)
    p=c.beginPath(); p.moveTo(X(poly[0][0]),Y(poly[0][1])); [p.lineTo(X(x),Y(y)) for x,y in poly[1:]]; p.close(); c.setLineWidth(.6); c.setStrokeGray(0); c.drawPath(p)
    for f in b.GetFootprints():
        r=f.GetReference()
        if r in('J1','J4'):
            c.setFillGray(.6)
            for q in f.Pads():
                if q.IsOnLayer(P.F_Cu): g=q.GetBoundingBox(); c.rect(X(m(g.GetX())),Y(m(g.GetBottom())),m(g.GetWidth())*K,m(g.GetHeight())*K,stroke=0,fill=1)
            continue
        if f.IsFlipped() or r[0]=='H': continue
        w=body(f)
        if not w: continue
        c.setLineWidth(.25); c.setStrokeGray(.45); c.setFillGray(.93 if r in BIG else 1); c.rect(X(w[0]),Y(w[3]),(w[2]-w[0])*K,(w[3]-w[1])*K,fill=1)
        if r in BIG:
            c.setFillGray(0); s=7 if w[2]-w[0]>18 else 5; c.setFont('Helvetica',s); xm,ym=(w[0]+w[2])/2,(w[1]+w[3])/2
            if a<=xm<=z: c.drawCentredString(X(xm),Y(ym)-2,BIG[r])
    c.setFillGray(1); c.setStrokeGray(0); c.setLineWidth(.4)
    for r in('H1','H2'): h=b.FindFootprintByReference(r).GetPosition(); c.circle(X(m(h.x)),Y(m(h.y)),2*K,fill=1)
    c.setStrokeColorRGB(.8,0,0); c.setLineWidth(.7); c.setDash(3,2); A1=319.13; c.line(X(A1+23.495),Y(Y0),X(A1+23.495),Y(127.2))
    for h in(22.55,82.55): c.circle(X(A1+15.875),Y(127.2-h),1.75*K)
    c.setDash(); c.restoreState(); return X,Y
M=12
def tag(x,y,t): w=c.stringWidth(t,'Helvetica',7)+6; c.setFillGray(1); c.rect(x-w/2,y-3,w,10,stroke=0,fill=1); c.setFillGray(0); c.setFont('Helvetica',7); c.drawCentredString(x,y,t)
# piece A: front end with the 486, and a tab that goes under piece B
X,Y=piece(M,12,X0,CUT+TAB)
c.setFont('Helvetica',6); c.setDash(4,2); c.setLineWidth(.4); c.line(X(CUT),Y(Y0)+4*K,X(CUT),Y(Y1)-4*K); c.setDash(); c.line(X(CUT+TAB),Y(Y0),X(CUT+TAB),Y(Y1))
c.saveState(); c.translate(X(CUT+TAB)+7,Y(85)); c.rotate(90); c.drawString(0,0,'tab: lies under piece B, whose left edge goes on the dashed line'); c.restoreState()
c.setFont('Helvetica-Bold',8); c.drawString(X(X0),Y(Y0)+4,'A  front end of the card'); tag(X(114.9),Y(131),'Zorro contacts')
# piece B: rear end with the bracket
X,Y=piece(M,128,CUT,X1)
c.setLineWidth(.4); c.setDash(4,2); c.line(X(CUT),Y(Y0)+4*K,X(CUT),Y(Y1)-4*K); c.setDash()
c.setFont('Helvetica-Bold',8); c.drawString(X(CUT),Y(Y0)+12,'B  rear end: bracket and HDMI on the right'); tag(X(280),Y(131),'ISA contacts'); tag(X(211.2),Y(131),'ISA, 16-bit part'); c.setFont('Helvetica',6)
c.saveState(); c.setFillColorRGB(.8,0,0); c.translate(X(X1)+16,Y(110)); c.rotate(90); c.drawString(0,0,"red dashes: Commodore's rear edge and bracket holes"); c.restoreState()
# scale
y0=297-246; c.setLineWidth(.5)
for i in range(101):
    h=4 if i%10==0 else 3 if i%5==0 else 1.8; c.line((M+i)*K,y0*K,(M+i)*K,(y0+h)*K)
    if i%10==0: c.setFont('Helvetica',6); c.drawCentredString((M+i)*K,(y0+4.6)*K,str(i))
c.line(M*K,y0*K,(M+100)*K,y0*K); c.rect(150*K,(y0-40)*K,50*K,40*K); c.setFont('Helvetica',7); c.drawCentredString(175*K,(y0-20)*K,'50 mm wide, 40 mm high')
T=['Print at 100 % (Actual size, not Fit to page). Before cutting, the scale above must measure 100.0 mm and the box 50 x 40 mm.',
'1. Cut out A along its outline and the end of the tab, B along its outline and the dashed line.',
'2. Slide the tab of A under B until B covers it up to the dashed line. Lay the bottom of the contacts along a ruler, then tape.',
'3. Joined, the card is 294.3 mm long and 106.0 mm high, 98.2 mm of it above the slot. Check that before you try it.',
'4. Glue it to card about 1.6 mm thick for the slots; trim the contacts 0.5 mm if they are tight. Power off, mains lead out.',
'5. Look at: both groups of contacts over their slots at once; the rear edge against the bracket (red: where Commodore has it);',
'    the front end against drives and cables; room beside the 486 for a heatsink (slots are about 20 mm apart).']
c.setFont('Helvetica',6.6)
for i,t in enumerate(T):
    y=y0-5-i*4.6; w=t
    while c.stringWidth(w,'Helvetica',6.6)>134*K: w=w[:-1]
    if len(w)<len(t): w=t[:w.rfind(' ')]
    c.drawString(M*K,y*K,t)
c.showPage(); c.save(); print(OUT)
