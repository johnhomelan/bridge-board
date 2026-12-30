# Chooses which FPGA pin and which channel of a buffer or resistor network carries each signal, so that the wires are short and
# seldom cross, from the places in build/full/places.json. Writes tools/full_pins.json, which gen_full.py reads.
import json,math,os,collections,itertools
import numpy as np
from scipy.optimize import linear_sum_assignment as lsa
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); I=json.load(open(ROOT+'/build/full/intent.json')); PL=json.load(open(ROOT+'/build/full/places.json')); XY=PL['pads']
nets={p['ref']:dict(p['nets']) for p in I['parts'] if p['ref'][0]!='#'}; RAIL={'GND','+3V3','+5V','+1V1','VCPU','VCCAUX','+2V5',None}
b8=[39,40,41,44,45,48,50,51,52]; flash={46,47,49}
def where(net,skip): return [XY[r][p] for r,m in nets.items() if r not in skip for p,n in m.items() if n==net and p in XY[r]]
def near(q,L): return min((math.dist(q,o) for o in L),default=0)
def cost(q,net,skip):                                        # the squares keep neighbours in order; the middle of the net matters a little too
    L=where(net,skip); 
    if net in RAIL or not L: return 0
    c=(sum(v[0] for v in L)/len(L),sum(v[1] for v in L)/len(L)); d=near(q,L); return d*d/40+d+.15*math.dist(q,c)
# pools of pins whose nets may be exchanged: lists of slots, each slot a list of (ref, pin) that move together
bA=[None,[47,46,44,43,41,40,38,37],[36,35,33,32,30,29,27,26]]; bB=[None,[2,3,5,6,8,9,11,12],[13,14,16,17,19,20,22,23]]
chan=lambda u:[[(u,str(bA[g][k])),(u,str(bB[g][k]))] for g in(1,2) for k in range(8)]
pools=[('buffers',chan('U10')+chan('U11')),('buffers',chan('U8')+chan('U9'))]+[('buffers',chan(u)) for u in('U16','U17','U18','U20','U21','U22','U23')]+[('network',[[(f'RN{i}',str(p))] for p in range(2,10)]) for i in range(1,10)]
fp={'U1':'cpu','U2':'bridge','U40':'zorro','U41':'video'}; ECP=('U1','U2')
pools+=[('buffers',[[('U42',str(p))] for p in q]) for q in((1,2,3,4,5,18,19,20,21,22,23,24,25,26,27,28,42,43,44),(7,8,9,10,13,14,15,16),(29,30,31,32,35,36,37,38))]+[('buffers',[[('U44',str(p)),('U44',str(20-p))] for p in range(2,10)])]
XCLK={'U40':(92,128),'U41':(49,128,109,110,120)}      # these keep what they have, see gen_full.py
for u in('U40','U41'): pools+=[('fpga',[[(u,p)] for p in I[fp[u]] if int(p) not in XCLK[u]]+([[(u,str(p))] for p in(41,42,43,47,48,140,141,142,143,96,97,98,99,100,104,105,106,107) if str(p) not in I['zorro']] if u=='U40' else []))]
for u,t in fp.items():
    if u not in ECP: continue
    used=[int(p) for p in I[t]]; pools+=[('fpga',[[(u,str(p))] for p in RING]) for RING in ([p for p in ([*range(110,145)]+[*range(1,38)]+[*range(67,109)]) if str(p) in XY[u] and p!=93 and not(u=='U1' and p in(108,121)) and p not in b8 and (p in used or nets[u].get(str(p)) is None)],b8)]
def total(): 
    t=0
    for n in {n for m in nets.values() for n in m.values()}-RAIL:
        L=where(n,()); 
        if L: t+=max(v[0] for v in L)-min(v[0] for v in L)+max(v[1] for v in L)-min(v[1] for v in L)
    return t
IOPIN=set(json.load(open(ROOT+'/build/full/iopins.json'))); print('before %.0f mm'%total())
for it in range(6):
    for kind,sl in pools:
        if kind=='fpga' and sl[0][0][0] in ECP: sl=[s for s in sl if int(s[0][1]) in IOPIN]
        cur=[tuple(nets[r].get(p) for r,p in s) for s in sl]; C=np.zeros((len(sl),len(sl))); refs={r for s in sl for r,_ in s}; memo={}
        W={}
        for i,c in enumerate(cur):
            for k,n in enumerate(c):
                if n in RAIL: continue
                L=where(n,refs) or [];  W[i,k]=(L,(sum(v[0] for v in L)/len(L),sum(v[1] for v in L)/len(L)) if L else None)
        for i,c in enumerate(cur):
            for j,s in enumerate(sl):
                for k,(r,p) in enumerate(s):
                    if (i,k) in W and W[i,k][0]: L,m=W[i,k]; q=XY[r][p]; d=near(q,L); C[i,j]+=d*d/40+d+.15*math.dist(q,m)
        a,z=lsa(C)
        for i,j in zip(a,z):
            for (r,p),n in zip(sl[j],cur[i]): nets[r][p]=n
    print('round',it,'%.0f mm'%total())
port={}
out={'nets':{}}
for kind,sl in pools:
    if kind!='fpga':
        for s in sl:
            for r,p in s: out['nets'].setdefault(r,{})[p]=nets[r].get(p)
for u,t in fp.items():
    old={}
    for p in I[t]: n=next(q for q in I['parts'] if q['ref']==u)['nets'].get(p); old[n]=I[t][p]
    out[t]={p:old[n] for p,n in nets[u].items() if n in old}; assert sorted(out[t].values())==sorted(I[t].values()),t
json.dump(out,open(ROOT+'/tools/full_pins.json','w'),indent=0,sort_keys=True)
