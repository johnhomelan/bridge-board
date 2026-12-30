# Power-up of the full card in ngspice: do the supplies come up in the order the FPGAs want, how large is the surge, does anything overshoot?
# The regulators are modelled from their data sheets (soft start, 3 A limit, enable threshold), not with makers' models. Ten minutes.
import subprocess,os
os.makedirs(os.path.dirname(os.path.abspath(__file__))+"/../build/full/power",exist_ok=True); os.chdir(os.path.dirname(os.path.abspath(__file__))+"/../build/full/power")
def deck(tr,ss1,ss2,ven,load,capk,cpu5):
  vc = f"""
* 486 supply: buck U38 or Q3 (5 V chip)
"""+(f"""Mq vcpu g v5 v5 PQ W=1 L=1
Rg g 0 1.1k
Rgu v5 g 10k
""" if cpu5 else f"""Bc3 0 ss3 I='v(v5)>2.55 ? (v(ss3)<1 ? 1u/{ss1} : 0) : 0'
Css3 ss3 0 1u
Rss3 ss3 0 100meg
Bo3 0 vcpu I='max(0,min(3,60*(3.457*min(v(ss3),1)-v(vcpu))))'
Bi3 v5 0 I='max(0,min(3,60*(3.457*min(v(ss3),1)-v(vcpu))))*max(v(vcpu),0)/0.88/max(v(v5),1)'
* 
""")
  return f"""power-up
Vs s 0 PWL(0 0 1m 0 {1e-3+tr} 5 1 5)
Rs s a 0.02
Ls a v5 80n
Cin v5 e1 {126e-6*capk}
Re1 e1 0 4m
Bss1 0 ss1 I='v(v5)>2.55 ? (v(ss1)<1 ? 1u/{ss1} : 0) : 0'
C1 ss1 0 1u
Rq1 ss1 0 100meg
Bo1 0 v33 I='max(0,min(3,60*(3.315*min(v(ss1),1)-v(v33))))'
Bi1 v5 0 I='max(0,min(3,60*(3.315*min(v(ss1),1)-v(v33))))*max(v(v33),0)/0.88/max(v(v5),1)'
Co1 v33 0 {36e-6*capk}
Bl1 v33 0 I='{load}*1.9*(v(v33)>1.5 ? v(v33)/3.3 : 0)'
Bss2 0 ss2 I='(v(v5)>2.55 && v(v33)>{ven}) ? (v(ss2)<1 ? 1u/{ss2} : 0) : 0'
C2 ss2 0 1u
Rq2 ss2 0 100meg
Bo2 0 v11 I='max(0,min(3,60*(1.1*min(v(ss2),1)-v(v11))))'
Bi2 v5 0 I='max(0,min(3,60*(1.1*min(v(ss2),1)-v(v11))))*max(v(v11),0)/0.82/max(v(v5),1)'
Co2 v11 0 {31.6e-6*capk}
Bl2 v11 0 I='{load}*0.8*max(v(v11),0)/1.1'
* 2.5 V regulator from 3.3 V: 0.4 ohm pass, 1 A limit
Bo4 v33 v25 I='v(v33)>1.2 ? max(0,min(1,min((v(v33)-v(v25))/0.4,40*(2.5-v(v25))))) : 0'
Co4 v25 0 {20.8e-6*capk}
Rl4 v25 0 60
{vc}Co3 vcpu 0 {32e-6*capk}
Bl3 vcpu 0 I='{load}*1.5*max(v(vcpu),0)/{5 if cpu5 else 3.457}'
.model PQ PMOS(VTO=-0.9 KP=28 RD=0.03 LAMBDA=0.01)
.tran 1u {1e-3+tr+6e-3} uic
.control
run
wrdata out.txt v(v5) v(v33) v(v11) v(v25) v(vcpu) i(Vs)
.endc
.end
"""
def run(*a):
  open('d.cir','w').write(deck(*a)); r=subprocess.run(['ngspice','-b','d.cir'],capture_output=True,text=True)
  R=[list(map(float,l.split())) for l in open('out.txt')]; T=[x[0] for x in R]; g=lambda k:[x[2*k+1] for x in R]
  v5,v33,v11,v25,vc,i=[g(k) for k in range(6)]; up=lambda v,l:next((t for t,x in zip(T,v) if x>=l),None)
  bad=[]
  por=lambda a,b,c: max(up(v11,a),up(v25,b),up(v33,c))
  p=por(.9,2.0,.95)                      # earliest possible release
  flash=up(v33,2.7); margin=(p-flash)*1e6
  dip=lambda v:max((max(v[:k+1])-v[k]) for k in range(0,len(v),5))
  return dict(ramp_ms=a[0]*1e3,margin_us=round(margin),peakA=round(max(-x for x in i),1),v5dip=round(dip(v5),2),dip33=round(dip(v33),3),dip11=round(dip(v11),3),end=[round(v[-1],2) for v in (v5,v33,v11,v25,vc)],over33=round(max(v33),2),overcpu=round(max(vc),2))
if __name__=='__main__':
  w=[]
  for tr in (0.2e-3,2e-3,20e-3):
   for ss1,ss2,ven in ((800e-6,800e-6,.95),(1000e-6,600e-6,.4),(600e-6,1000e-6,1.2)):
    for load,ck in ((0.1,.6),(1,1)):
     for c5 in (0,1):
      r=run(tr,ss1,ss2,ven,load,ck,c5); r['case']=(ss1*1e6,ss2*1e6,ven,load,ck,c5); w.append(r); print(r)
  print('least margin',min(x['margin_us'] for x in w),'us; peak current',max(x['peakA'] for x in w))
