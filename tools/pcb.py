import os
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
B=os.path.join(ROOT,'build'); os.makedirs(B,exist_ok=True)
import pcbnew as P, xml.etree.ElementTree as E
D=ROOT+'/kicad/'; b=P.BOARD(); mm=P.FromMM; V=lambda x,y:P.VECTOR2I(mm(x),mm(y))
b.SetCopperLayerCount(4); b.GetDesignSettings().SetBoardThickness(mm(1.6))
X0,Y0,W,H=50,50,129.8,85.0
r=E.parse(B+'/netlist.xml').getroot(); comp={c.get('ref'):c for c in r.iter('comp')}
nets={}
for n in r.iter('net'):
    ni=P.NETINFO_ITEM(b,n.get('name')); b.Add(ni)
    for x in n.iter('node'):
        if x.get('ref')=='J1': nets[x.get('pin')]=ni
f=P.FootprintLoad(D+'bridgeboard.pretty','Zorro_II_CardEdge'); f.SetFPID(P.LIB_ID('bridgeboard','Zorro_II_CardEdge'))
f.SetReference('J1'); f.SetValue('Zorro II 100-pin edge'); f.SetPosition(V(X0+W/2,Y0+H))
c=comp['J1']; f.SetPath(P.KIID_PATH(c.find('sheetpath').get('tstamps')+c.find('tstamps').text))
b.Add(f)
for p in f.Pads():
    if p.GetNumber() in nets: p.SetNet(nets[p.GetNumber()])
pt=[(X0,Y0),(X0+W,Y0),(X0+W,Y0+H),(X0,Y0+H)]
for a,z in zip(pt,pt[1:]+pt[:1]):
    s=P.PCB_SHAPE(b); s.SetShape(P.SHAPE_T_SEGMENT); s.SetLayer(P.Edge_Cuts); s.SetWidth(mm(.1)); s.SetStart(V(*a)); s.SetEnd(V(*z)); b.Add(s)
t=P.PCB_TEXT(b); t.SetText('A2000 bridgeboard prototype rev A - UNTESTED'); t.SetPosition(V(X0+W/2,Y0+4)); t.SetLayer(P.F_SilkS); t.SetTextSize(V(1.2,1.2)); b.Add(t)
P.SaveBoard(D+'z2_janus_proto.kicad_pcb',b)
b=P.LoadBoard(D+'z2_janus_proto.kicad_pcb'); P.WriteDRCReport(b,B+'/drc.txt',P.EDA_UNITS_MILLIMETRES,False)
pads={p.GetNumber():p for p in b.FindFootprintByReference('J1').Pads()}
x=lambda n:round(P.ToMM(pads[n].GetPosition().x),2); L=lambda n:pads[n].GetLayerName() if hasattr(pads[n],'GetLayerName') else ''
print('pads',len(pads),{n:(x(n),pads[n].IsOnLayer(P.F_Cu),pads[n].GetNetname()) for n in('1','2','5','6','11','12','63','99','100')})
