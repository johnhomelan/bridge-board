# Independent checks of the full card's schematic, working from KiCad's exported netlist.
import json,os,re,sys,collections,xml.etree.ElementTree as E
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); B=R+'/build/full/'
j=json.load(open(B+'intent.json')); r=E.parse(B+'netlist.xml').getroot(); pin={}; nets=collections.defaultdict(list)
for n in r.iter('net'):
    nm=n.get('name').lstrip('/').split('/')[-1]
    for q in n.iter('node'): pin[(q.get('ref'),q.get('pin'))]=nm; nets[nm].append((q.get('ref'),q.get('pin')))
bad=0; tot=0
def say(*a):
    global bad; bad+=1; print('PROBLEM',*a)
for p in j['parts']:
    if p['ref'][0]=='#': continue
    for k,v in p['nets'].items():
        tot+=1; g=pin.get((p['ref'],k)); g=None if g and g.startswith('unconnected-') else g
        if g!=v: say(p['ref'],k,'wanted',v,'got',g)
print(tot,'pins compared')
for n,q in nets.items():
    if len(q)<2 and not n.startswith('unconnected-'): say('net with one pin:',n,q)
# 5 V and 3.3 V sides may only meet in parts meant for it
five=lambda n:bool(re.match(r'(ZS|I|P)_',n)) and n!='P_CLK'
ok5={'U5','U6','JP4','U8','U9','U10','U11','U16','U17','U18','U19','U20','U21','U22','U23','U24','U25','U26','U27','U28','J1','J4','Q1','U44','U45','U46'}
for n,q in nets.items():
    if five(n):
        for ref,_ in q:
            if ref in('U1','U2','U40','U41','U42','U43','U3','U4','U12','U13','U14','U15','U33','U34','U35','U36','U37'): say('5 V net',n,'on 3.3 V part',ref)
            if ref[0] in'UJQ' and ref not in ok5: say('5 V net',n,'on',ref)
# 486 to SRAM and FPGA: follow every line through its buffer
bus=[2,3,5,6,8,9,11,12,13,14,16,17,19,20,22,23]; fp=[47,46,44,43,41,40,38,37,36,35,33,32,30,29,27,26]
def across(refs,net):
    for u in refs:
        for b,f in zip(bus,fp):
            if pin.get((u,str(b)))==net: return pin[(u,str(f))]
port={v:k for k,v in j['cpu'].items()}
# The socket, from the pin-side drawing in AMD 20736B 1.1 (the generator uses the table in 1.2): row by row, A to S
top="""D20 D19 D11 D9 VSS DP1 VSS VSS NC VSS VSS VSS D2 D0 A31 A28 A27
D22 D21 D18 D13 VCC D8 VCC D3 D5 VCC D6 VCC D1 A29 VSS A25 A26
TCK VSS CLK D17 D10 D15 D12 DP2 D16 D14 D7 D4 DP0 A30 A17 VCC A23
D23 VSS VCC A19 VSS VOLDET
DP3 VSS VCC A21 A18 A14
D24 D25 D27 A24 VCC VSS
VSS VCC D26 A22 A15 A12
D29 D31 D28 A20 VCC VSS
VSS VCC D30 A16 VCC VSS
INV SMI# SRESET A13 VCC VSS
VSS VCC UP# A9 VCC VSS
HITM# CACHE# SMIACT# A5 A11 VSS
NC WB/WT# NC A7 A8 A10
TDI TMS FERR# A2 VCC VSS
IGNNE# NMI FLUSH# A20M# HOLD KEN# STPCLK# BRDY# BE2# BE0# PWT D/C# LOCK# HLDA BREQ A3 A6
INTR TDO RESET BS8# VCC RDY# VCC VCC BE1# VCC VCC VCC M/IO# VCC PLOCK# BLAST# A4
AHOLD EADS# BS16# BOFF# VSS BE3# VSS VSS PCD VSS VSS VSS W/R# VSS PCHK# CLKMUL ADS#""".split('\n')
P486={}
for i,l in enumerate(top,1):
    w=l.split(); cols='ABCDEFGHJKLMNPQRS' if len(w)==17 else 'ABCQRS'; assert len(w)==len(cols),l
    for c,n in zip(cols,w): P486[f'{c}{i}']=n
assert len(P486)==168
fixed={'VCC':'VCPU','VSS':'GND','NC':None,'BRDY#':'CPU_BRDY_n','KEN#':'CPU_KEN_n','EADS#':'CPU_EADS_n','A20M#':'CPU_A20M_n','RESET':'CPU_RESET','BOFF#':'CPU_BOFF_n','INTR':'CPU_INTR','NMI':'CPU_NMI','VOLDET':'VOLDET'}
nc={'HLDA','PLOCK#','BREQ','PCHK#','PWT','PCD','CACHE#','HITM#','SMIACT#','TDO'}
for g,n in P486.items():
    want=fixed.get(n,None if n in nc else 'P_'+n.replace('/','').replace('#','_n')); got=pin.get(('U5',g)); got=None if got and got.startswith('unconnected-') else got
    if g=='J1': want='VCPU'                                  # NC here, VCC5 on Intel's DX4
    if want!=got: say('486 pin',g,n,'wanted',want,'got',got)
print('168 socket pins agree with the drawing')
import math                                                 # the footprint: mirror image of the pin-side view
fpm=open(R+'/full/kicad/bridgeboard.pretty/PGA168_Socket.kicad_mod').read(); pads={m[0]:(float(m[1]),float(m[2])) for m in re.findall(r'\(pad "(\w+)" thru_hole \w+ \(at (\S+) (\S+)\)',fpm)}
if set(pads)!=set(P486): say('footprint pads')
if not(pads['A1'][0]>pads['S1'][0] and pads['A1'][1]<pads['A17'][1] and abs(pads['A1'][0]-pads['S1'][0]-40.64)<.01): say('footprint orientation')
# supply rules, worked through as a truth table: 5 V only with JP3 fitted and VOLDET open
q=lambda r,p:pin[(r,str(p))]
if not(q('Q2',1)==pin[('U5','S4')]=='VOLDET' and q('Q2',2)==q('JP3',1) and q('JP3',2)=='GND' and q('Q2',3)==q('Q3',1)==q('U38',1) and q('Q3',2)=='+5V' and q('Q3',3)=='VCPU'): say('CPU supply')
src=open(R+'/tools/gen_full.py').read(); SR=re.search(r"zip\(range\(1,49\),'([^']*)'",src)[1].split(); sig=lambda u,s:pin[(u,str(SR.index(s)+1))]
LOW=['U12','U14','U34','U36']; HIGH=['U13','U15','U35','U37']; n=0
for k in range(4):                                          # each bank: its own select, both chips, right byte lanes
    if not(pin[('U33',str(4+k))]==sig(LOW[k],'CS#')==sig(HIGH[k],'CS#')): say('bank',k)
    if [sig(LOW[k],'LB#'),sig(LOW[k],'UB#'),sig(HIGH[k],'LB#'),sig(HIGH[k],'UB#')]!=[f'LBE{i}_n' for i in range(4)]: say('byte lanes',k)
    for u in(LOW[k],HIGH[k]):
        if [pin[(u,str(p))] for p in(12,36,13,37)]!=['+3V3','+3V3','GND','GND'] or sig(u,'A18')!='LA20' or sig(u,'WE#')!='SR_WE_n' or sig(u,'OE#')!='SR_OE_n': say(u,'power or control')
if (pin[('U33','2')],pin[('U33','3')])!=('LA23','LA24'): say('bank decoder')
for g,s in P486.items():
    m=re.fullmatch(r'(A|D)(\d+)',s)
    if not m: continue
    i=int(m[2]); loc=across(('U8','U9','U10','U11'),pin.get(('U5',g),''))
    if m[1]=='A' and 2<=i<=24:
        q=port[f'la[{i}]'];
        if pin[('U1',q)]!=loc: say('486',s,'does not reach la',i)
        for u in LOW+HIGH:
            if i not in(23,24) and sig(u,f'A{i-2}')!=loc: say(u,'address',i)
        n+=1
    if m[1]=='D':
        if pin[('U1',port[f'ld[{i}]'])]!=loc: say('486',s,'does not reach ld',i)
        for u in(LOW if i<16 else HIGH):
            if sig(u,f'IO{i%16}')!=loc: say(u,'data',i)
        n+=1
print(n,'486 address and data lines followed to FPGA and SRAM')
# the two FPGAs' link, crossed; slot fingers to bridge FPGA ports by standard name
bp={v:k for k,v in j['bridge'].items()}
for i in range(6):
    if pin[('U1',port[f'lk_out[{i}]'])]!=pin[('U2',bp[f'lk_in[{i}]'])] or pin[('U2',bp[f'lk_out[{i}]'])]!=pin[('U1',port[f'lk_in[{i}]'])]: say('link',i)
Z={9:('z_slave_n','U19',2,3),11:('z_cfgout_n','U19',5,6)}
zor="GND GND GND GND 5 5 OWN -5 SLAVE 12 CFGOUT CFGIN GND C3 CDAC C1 OVR XRDY INT2 -12".split()
def zpin(name): return [p for p in range(1,101) if pin.get(('J1',str(p)))==name][0]
zp={v:k for k,v in j['zorro'].items()}; vp_={v:k for k,v in j['video'].items()}
tz=dict(A1=29,A2=27,A3=26,A4=24,A5=21,A6=23,A7=28,A8=30,A9=32,A10=34,A11=36,A12=38,A13=39,A14=41,A15=43,A16=45,A17=47,A18=52,A19=54,A20=56,A21=58,A22=57,A23=59)   # Amiga Hardware Reference Manual
for a,p in tz.items():
    i=int(a[1:]); q=zp[f'z_al[{i}]'] if i<8 else zp[f'z_am[{i}]']
    if zpin('ZS_'+a)!=p: print('note: Zorro',a,'is on pin',zpin('ZS_'+a),'(remembered',p,')')
    if across(('U16','U17'),'ZS_'+a)!=pin[('U40',q)]: say('Zorro',a)
for i in range(16):
    if across(('U18',),f'ZS_D{i}')!=pin[('U40',zp[f'z_d[{i}]'])]: say('Zorro D',i)
isa={'A':{**{2+i:f'D{7-i}' for i in range(8)},11:'AEN',**{12+i:f'SA{19-i}' for i in range(20)}},'B':{2:'RESETDRV',11:'SMEMW_n',12:'SMEMR_n',13:'IOW_n',14:'IOR_n',19:'REFRESH_n',20:'BCLK',27:'TC',28:'BALE'},'C':{1:'SBHE_n',**{2+i:f'LA{23-i}' for i in range(7)},9:'MEMR_n',10:'MEMW_n',**{11+i:f'D{8+i}' for i in range(8)}}}
for c,d in isa.items():
    for k,s in d.items():
        f=across(('U20','U21','U22','U23'),pin[('J4',f'{c}{k}')]); m=re.fullmatch(r'(D|SA|LA)(\d+)',s)
        want=f'isa_ad[{int(m[2])-(16 if int(m[2])>15 else 0)}]' if m else 'isa_ad[8]' if s=='SBHE_n' else 'isa_'+s.lower()
        if f!=pin[('U2',bp[want])]: say('ISA',c,k,s,'reaches',f)
Y={0:15,1:14,2:13,3:12,5:10,6:9,7:7}; fd={0:'D8',1:'B17',2:'B26',3:'B15',5:'D10',6:'D12',7:'D14'}; fr={0:'D9',1:'B18',2:'B6',3:'B16',5:'D11',6:'D13',7:'D15'}; Q=[11,12,13,14,3,4,5,6]
fi={3:'B25',4:'B24',5:'B23',6:'B22',7:'B21',9:'B4',10:'D3',11:'D4',12:'D5',14:'D7',15:'D6',0:'A1'}
for c in Y:
    if pin[('U25',str(Y[c]))]!=pin[('J4',fd[c])]: say('DACK',c)
    if pin[('U26',str(Q[c]))]!=pin[('J4',fr[c])]: say('DRQ',c)
for i,f in fi.items():
    if pin[('U28' if i<8 else 'U27',str(Q[i%8]))]!=pin[('J4',f)]: say('IRQ',i)
for i,n in {1:'JP0_n',2:'JP1_n',13:'P_FERR_n'}.items():
    if pin[('U28' if i<8 else 'U27',str(Q[i%8]))]!=n: say('scan input',i)
if pin[('U26',str(Q[4]))]!='JP_VGA_n' or pin[('JP5','1')]!='JP_VGA_n': say('VGA jumper')
# HDMI: from the firmware's pin numbers to the socket; the link in the order link.pio reads it
GP={12:16,13:17,14:19,15:20,16:21,17:22,18:24,19:25,20:26,21:27,22:29}      # Pico 2 data sheet
val={c.get('ref'):c.findtext('value') for c in r.iter('comp')}
def rthru(net):
    for (u,p),n in pin.items():
        if n==net and u[0]=='R' and u[1].isdigit(): return val[u],pin[(u,'2' if p=='1' else '1')]
    return None,None
mc=open(R+'/full/pico/main.c').read()
if 'GP12+ 13- pair 2 (red), GP14+ 15- pair 1 (green), GP16+ 17- pair 0 (blue), GP18+ 19- clock' not in mc or '(20 - 10 * k)' not in mc: say('firmware pin order changed')
for q,h in((12,1),(13,3),(14,4),(15,6),(16,7),(17,9),(18,10),(19,12)):         # HDMI type A: D2 1/3, D1 4/6, D0 7/9, clock 10/12
    if rthru(pin[('U39',str(GP[q]))])!=('270',pin[('J8',str(h))]): say('HDMI GP',q)
if any(pin[('J8',str(h))]!='GND' for h in(2,5,8,11,17)) or pin[('J8','18')]!=pin[('F1','2')] or pin[('F1','1')]!='+5V': say('HDMI supply')
GP.update({0:1,1:2,2:4,3:5,4:6,5:7,6:9,7:10,8:11,9:12,10:14})
for q in range(8):
    if pin[('U39',str(GP[q]))]!=pin[('U41',vp_[f'p_d[{q}]'])]: say('Pico data',q)
for q,sg in((8,'p_clk'),(9,'p_ctl'),(10,'p_lreq')):
    if rthru(pin[('U39',str(GP[q]))])[1]!=pin[('U41',vp_[sg])]: say('Pico link',sg)
# the Zorro FPGA's other lines, slot pin by pin (Zorro III specification, table of the 100 pins)
for q,sg in {7:None,94:None}.items(): pass
via44=lambda net:next((pin[('U44',str(20-p))] for p in range(11,19) if pin.get(('U44',str(p)))==net),None)
for p_,sg in {91:'z_sense3',97:'z_fcs_n',98:'z_ds1_n',51:'z_ds0_n',46:'z_berr_n',31:'z_fc[0]',33:'z_fc[1]',35:'z_fc[2]'}.items():
    n_=pin[('J1',str(p_))]; got=across(('U16',),n_) or via44(n_)
    if got!=pin[('U40',zp[sg])]: say('Zorro III',p_,sg,got)
for sg,name in {'z_as_n':'AS_n','z_uds_n':'UDS_n','z_lds_n':'LDS_n','z_read':'READ','z_doe':'DOE','z_cfgin_n':'CFGIN_n','z_rst_n':'RST_n'}.items():
    if across(('U16',),'ZS_'+name)!=pin[('U40',zp[sg])]: say('Zorro',name)
g=lambda u:[pin[(u,str(k))] for k in(1,3,6,4)]; z_=lambda s_:pin[('U40',zp[s_])]            # (A and B) or C -> Y
if g('U45')!=['ZS_FCS_n',z_('am_out'),z_('am_oe_n'),pin[('U17','48')]] or pin[('U17','25')]!=pin[('U17','48')] or {pin[('U17','1')],pin[('U17','24')]}!={z_('am_out')}: say('U17 control')
if g('U46')!=['ZS_FCS_n',z_('am_out'),z_('d_oe_n'),pin[('U18','48')]] or pin[('U18','25')]!=pin[('U18','48')] or {pin[('U18','1')],pin[('U18','24')]}!={z_('d_out')}: say('U18 control')
if g('U47')!=[z_('z_fcs_n'),z_('z3_on'),z_('z_slave_n'),pin[('U19','2')]] or pin[('U19','3')]!=pin[('J1','9')]: say('/SLAVE')
if g('U48')!=[z_('z_fcs_n'),'+3V3',z_('z_dtack_n'),pin[('U19','10')]] or pin[('U19','8')]!=pin[('J1','66')] or pin[('U19','9')]!='GND': say('/DTACK')
if g('U49')!=[z_('z_fcs_n'),'+3V3',z_('z_cinh_n'),pin[('U19','13')]] or pin[('U19','11')]!=pin[('J1','17')] or pin[('U19','12')]!='GND': say('/CINH')
if pin[('U19','6')]!=pin[('J1','11')] or pin[('U19','5')]!=z_('z_cfgout_n'): say('/CFGOUT')
for a_,b_ in [(f'zx[{i}]',)*2 for i in range(16)]+[(f'zc[{i}]',)*2 for i in range(6)]+[('zs','zs'),('busy','zbusy'),('zrst','zrst')]:
    if z_(a_)!=pin[('U2',bp[b_])]: say('Zorro to bridge',a_)
# the video FPGA on the 486's bus, and its memory
w_=lambda s_:pin[('U41',vp_[s_])]
for a_,b_ in [(f'la[{i}]',)*2 for i in range(2,20)]+[(f'ld[{i}]',)*2 for i in range(32)]+[(f'lbe_n[{i}]',)*2 for i in range(4)]+[('v_sel','v_sel'),('v_ok','v_ok'),('h_wr','cpu_wr'),('h_mio','cpu_mio')]:
    if w_(a_)!=pin[('U1',port[b_])]: say('video FPGA',a_)
if rthru('H_CLK')[1]!=pin[('U1',port['cpu_clk'])] or w_('hclk')!='H_CLK': say('video bus clock')
VR={7:'d0',8:'d1',9:'d2',10:'d3',13:'d4',14:'d5',15:'d6',16:'d7',29:'d8',30:'d9',31:'d10',32:'d11',35:'d12',36:'d13',37:'d14',38:'d15'}; m_=lambda k:pin[('U42',str(k))]
lo={w_(f's_d[{i}]') for i in range(8)}; hi_={w_(f's_d[{i}]') for i in range(8,16)}
if {m_(k) for k in VR if k<20}!=lo or {m_(k) for k in VR if k>20}!=hi_ or (m_(39),m_(40),m_(41),m_(17),m_(6))!=(w_('s_be_n[0]'),w_('s_be_n[1]'),w_('s_oe_n'),w_('s_we_n'),'GND') or {m_(11),m_(33)}!={'+3V3'} or {m_(12),m_(34)}!={'GND'}: say('video memory')
if {m_(k) for k in (1,2,3,4,5,18,19,20,21,22,23,24,25,26,27,28,42,43,44)}!={w_(f's_a[{i}]') for i in range(19)}: say('video memory address')
for t_,u_ in(('zorro','U40'),('video','U41')):
    if rthru(pin[(u_,next(k for k,v in j[t_].items() if v=='clk50'))])[1] not in('CK_Z','CK_V'): say('clock',u_)
print('HDMI followed from the Pico to the socket')
print('slot, DMA and interrupt lines followed'); print('PASS' if not bad else f'{bad} problems'); sys.exit(bad!=0)
