# Checks the routed board against the netlist, independently of the scripts that drew it.
import os,collections
import pcbnew as P, xml.etree.ElementTree as E
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); ISA=os.environ.get('CARD')=='isa'; HOME=ROOT+('/isa' if ISA else ''); B=ROOT+('/build/isa' if ISA else '/build'); NAME='isa_proto' if ISA else 'z2_janus_proto'; mm=P.ToMM
b=P.LoadBoard(HOME+'/kicad/'+NAME+'.kicad_pcb'); r=E.parse(B+'/netlist.xml').getroot()
w={(x.get('ref'),x.get('pin')):n.get('name') for n in r.iter('net') for x in n.iter('node')}
h={(f.GetReference(),p.GetNumber()):p.GetNetname() for f in b.GetFootprints() for p in f.Pads() if p.GetNumber()}
print(len(w),'netlist pins,',sum(h.get(k)!=v for k,v in w.items()),'differ on the board;',len(set(h)-set(w)),'extra pads')
b.BuildConnectivity(); print('unconnected:',b.GetConnectivity().GetUnconnectedCount(False))
L=collections.Counter(); W={}; vias=collections.Counter()
for t in b.GetTracks():
    n=t.GetNetname()
    if t.GetClass()=='PCB_VIA':
        vias[n]+=1
        if mm(t.GetPosition().y)>124.2: print('via among fingers',n)
    else: L[n]+=mm(t.GetLength()); W[n]=min(W.get(n,9),mm(t.GetWidth()))
tot={n[2:]:L['F_'+n[2:]]+L[n] for n in L if n[:2]=='Z_' and 'F_'+n[2:] in L}
print('Zorro signals, finger to FPGA: shortest %.0f, longest %.0f mm'%(min(tot.values()),max(tot.values())),'; /SLAVE %.0f, /AS %.0f mm; clock %.0f mm'%(tot['SLAVE_n'],tot['AS_n'],L['CLK50']+L['CLK50_R']))
print('vias',dict((k,vias[k]) for k in('GND','+3V3','+1V1','+5V','VCCAUX')),'total',sum(vias.values()))
print('narrowest track: %.2f mm'%min(W.values()),'; supply tracks',{k:round(W[k],2) for k in('+2V5','VCCAUX','SW33','SW11')})
for z in b.Zones():
    f=z.GetFilledPolysList(z.GetLayer()); print('zone',z.GetNetname(),b.GetLayerName(z.GetLayer()),f.OutlineCount(),'piece(s)')
