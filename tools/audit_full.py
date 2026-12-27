# Checks the routed full card against the netlist, independently of the scripts that drew it, and measures what matters for speed.
import os,sys,collections
import pcbnew as P, xml.etree.ElementTree as E
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); mm=P.ToMM
b=P.LoadBoard(sys.argv[1] if len(sys.argv)>1 else ROOT+'/full/kicad/bridgeboard486.kicad_pcb'); r=E.parse(ROOT+'/build/full/netlist.xml').getroot(); bad=0
w={(x.get('ref'),x.get('pin')):n.get('name') for n in r.iter('net') for x in n.iter('node')}
h={(f.GetReference(),p.GetNumber()):p.GetNetname() for f in b.GetFootprints() for p in f.Pads() if p.GetNumber()}
d=[k for k,v in w.items() if h.get(k)!=v]; print(len(w),'netlist pins,',len(d),'differ on the board',d[:5]); bad+=len(d)
b.BuildConnectivity(); c=b.GetConnectivity(); u=c.GetUnconnectedCount(False); print('connections still open:',u); bad+=u
L=collections.Counter(); vias=collections.Counter(); W={}
for t in b.GetTracks():
    n=t.GetNetname()
    if t.GetClass()=='PCB_VIA':
        vias[n]+=1
        if mm(t.GetPosition().y)>124.2: print('via among fingers',n); bad+=1
    else: L[n]+=mm(t.GetLength()); W[n]=min(W.get(n,9),mm(t.GetWidth()))
def group(name,f): q=[(round(L[n]),n) for n in L if f(n)]; print(f'{name}: {len(q)} nets, copper from {min(q)[0]} to {max(q)[0]} mm ({max(q)[1]})')
import re
group('SRAM address',lambda n:re.fullmatch(r'LA\d+',n)); group('SRAM data',lambda n:re.fullmatch(r'LD\d+',n)); group('SRAM control',lambda n:n in('SR_OE_n','SR_WE_n') or n[:4]=='LBE' or n[:5]=='SR_CE'); group('486 side',lambda n:re.fullmatch(r'P_[AD]\d+',n)); group('486 control',lambda n:n[:4]=='CPU_' or n=='P_CLK'); group('HDMI',lambda n:n[:3] in('PI_','TM_') and n[-1] in 'PN'); group('Zorro',lambda n:n[:3]=='ZS_'); group('ISA slot',lambda n:n[:2]=='I_')
print('vias',sum(vias.values()),dict((k,vias[k]) for k in('GND','+3V3','+1V1','+5V','VCPU'))); print('narrowest supply tracks',{k:round(W[k],2) for k in('+5V','+2V5','VCCAUX','VCPU','+3V3','+1V1') if k in W})
for z in b.Zones():
    f=z.GetFilledPolysList(z.GetLayer()); print('zone',z.GetNetname(),b.GetLayerName(z.GetLayer()),f.OutlineCount(),'piece(s)')
print('PASS' if not bad else 'FAIL')
