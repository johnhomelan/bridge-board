import os
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
B=os.path.join(ROOT,'build'); os.makedirs(B,exist_ok=True)
B=os.path.join(ROOT,'build','isa') if os.environ.get('CARD')=='isa' else B
import json,re,xml.etree.ElementTree as E
it=json.load(open(B+'/intent.json')); r=E.parse(B+'/netlist.xml').getroot()
net={}
for n in r.iter('net'):
    for x in n.iter('node'): net[(x.get('ref'),x.get('pin'))]=(n.get('name'),x.get('pintype'))
bad=0;chk=0;by={}
for p in it['parts']:
    if p['ref'][0]=='#': continue
    for pin,want in p['nets'].items():
        got=net.get((p['ref'],pin),(None,))[0]; chk+=1
        if want is None: ok= got is None or got.startswith('unconnected-')
        else: ok= got==want; by.setdefault(want,[]).append((p['ref'],pin))
        if not ok: bad+=1; print('MISMATCH',p['ref'],pin,want,got)
extra=[k for k in net if k[0] not in {p['ref'] for p in it['parts']}]
print(chk,'pin connections checked,',bad,'wrong; extra',extra[:5])
print('single-pin nets:',[ (n,v) for n,v in by.items() if len(v)<2])
drv={}
for (ref,pin),(n,t) in net.items(): drv.setdefault(n,[]).append((ref,pin,t))
for n,v in drv.items():
    o=[x for x in v if x[2].split('+')[0] in('output','power_out')]
    if len(o)>1: print('multiple drivers',n,o)
    if n.startswith('Z_') and any(x[0]=='U1' for x in v): print('5V NET ON FPGA',n)
u1=[(p,n) for (r_,p),(n,_) in net.items() if r_=='U1']
print('5V on 3V3 parts:',[k for k,(n,_) in net.items() if n=='+5V' and k[0] in('U1','U2','U3','U4','U6','X1','J2','J3')])
# end-to-end: FPGA pin -> buffer -> connector pin
def path(z):
    f='F_'+z; b=[x for x in drv[f] if x[0] in('U2','U3','U4')][0]; c=[x for x in drv['Z_'+z] if x[0]==b[0]][0]; j=[x for x in drv['Z_'+z] if x[0]=='J1'][0]
    return b,c,j
import itertools
names={'1':{47:2,46:3,44:5,43:6,41:8,40:9,38:11,37:12,36:13,35:14,33:16,32:17,30:19,29:20,27:22,26:23}}['1']
ze=0
for n in [x[2:] for x in drv if x.startswith('F_') and x not in('F_SLAVE_n','F_CFGOUT_n') and 'Z_'+x[2:] in drv]:
    b,c,j=path(n)
    if names[int(b[1])]!=int(c[1]): ze+=1; print('channel',n,b,c)
print('buffer channels wrong:',ze)
