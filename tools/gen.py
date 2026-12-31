import os
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
B=os.path.join(ROOT,'build'); os.makedirs(B,exist_ok=True)
import json,re,uuid,os,sys
# CARD=isa builds the Zorro + ISA card in isa/kicad; the default is the Zorro-only card.
ISA=os.environ.get('CARD')=='isa'; HOME=ROOT+('/isa' if ISA else '')
if ISA: B=os.path.join(ROOT,'build','isa'); os.makedirs(B,exist_ok=True); os.makedirs(HOME+'/kicad',exist_ok=True)
OUT=HOME+'/kicad/'; LIB='/usr/share/kicad/symbols/'; PRJ='isa_proto' if ISA else 'z2_janus_proto'
NS=uuid.UUID('6f1c1d5e-3b1f-4c55-9a55-0a2000386d00'); _n=[0]
def U(): _n[0]+=1; return str(uuid.uuid5(NS,str(_n[0])))
# ---------- s-expressions ----------
class Q(str): pass
def parse(t):
    st=[[]]
    for m in re.finditer(r'"((?:[^"\\]|\\.)*)"|([()])|([^\s()"]+)',t):
        if m.group(2)=='(' : st.append([])
        elif m.group(2)==')': x=st.pop(); st[-1].append(x)
        elif m.group(3) is not None: st[-1].append(m.group(3))
        else: st[-1].append(Q(m.group(1)))
    return st[0][0]
def dump(x,d=0):
    if isinstance(x,Q): return '"'+x+'"'
    if not isinstance(x,list): return str(x)
    s='('+' '.join(dump(i,d+1) for i in x)+')'
    return s if len(s)<110 else '('+' '.join(dump(i,d+1) if not isinstance(i,list) else '\n'+'  '*(d+1)+dump(i,d+1) for i in x)+')'
_libs={}
def libsym(lib,name):
    if lib not in _libs: _libs[lib]={s[1]:s for s in parse(open(LIB+lib+'.kicad_sym').read()) if isinstance(s,list) and s[0]=='symbol'}
    s=json.loads(json.dumps(_libs[lib][name])); s=requote(_libs[lib][name])
    ext=[i for i in s if isinstance(i,list) and i[0]=='extends']
    if ext:
        p=libsym(lib,ext[0][1]); props={i[1]:i for i in s if isinstance(i,list) and i[0]=='property'}
        r=[]
        for i in p:
            if isinstance(i,list) and i[0]=='property' and i[1] in props: r.append(props.pop(i[1]))
            elif isinstance(i,list) and i[0]=='symbol': r.append(['symbol',Q(i[1].replace(p[1],name,1))]+i[2:])
            else: r.append(i)
        r[1]=Q(name); return r
    return s
def requote(x): return [requote(i) for i in x] if isinstance(x,list) else x
def prop(k,v,x=0,y=0,hide=False,just=None):
    e=['effects',['font',['size','1.27','1.27']]]
    if just: e.append(['justify',just])
    if hide: e.append('hide')
    return ['property',Q(k),Q(v),['at',x,y,0],e]
def mkpin(typ,x,y,ang,name,num,l=2.54):
    f=['effects',['font',['size','1.27','1.27']]]
    return ['pin',typ,'line',['at',x,y,ang],['length',l],['name',Q(name),f],['number',Q(num),f]]
def box(name,ref,units,fp='',w=30.48,ds=''):
    """units: list of (left pins, right pins, half-width) ; pin=(num,name,type)"""
    s=['symbol',Q(name),['pin_names',['offset','1.016']],['in_bom','yes'],['on_board','yes'],
       prop('Reference',ref,0,2.54),prop('Value',name,0,5.08),prop('Footprint',fp,0,0,True),prop('Datasheet',ds,0,0,True)]
    for u,(L,R,hw) in enumerate(units,1):
        n=max(len(L),len(R)); b=['symbol',Q(f'{name}_{u}_1'),
          ['rectangle',['start',-hw,0],['end',hw,-2.54*(n+1)],['stroke',['width','0.254'],['type','default']],['fill',['type','background']]]]
        for side,P in ((-1,L),(1,R)):
            for i,p in enumerate(P):
                if p: b.append(mkpin(p[2],round(side*(hw+2.54),2),round(-2.54*(i+1),2),0 if side<0 else 180,p[1],p[0]))
        s.append(b)
    return s
# ---------- FPGA data ----------
db=json.load(open(ROOT+'/build/iodb45.json')); meta={(x['row'],x['col'],x['pio']):x for x in db['pio_metadata']}
maxr=max(x['row'] for x in db['pio_metadata']); maxc=max(x['col'] for x in db['pio_metadata'])
IO={}
for k,v in db['packages']['TQFP144'].items():
    r,c,p=v['row'],v['col'],v['pio']; m=meta[(r,c,p)]
    nm=('PT%d'%c if r==0 else 'PB%d'%c if r==maxr else 'PL%d'%r if c==0 else 'PR%d'%r)+p
    IO[int(k)]=(nm,m['bank'],m.get('function',''))
DED={8:'GND',9:'VCCIO7',15:'GND',16:'VCCIO6',17:'VCCAUX',20:'VCC',21:'GND',29:'VCC',32:'GND',36:'VCCIO6',38:'VCC',42:'GND',43:'VCCIO8',53:'VCCAUX',54:'CCLK',55:'INITN',56:'DONE',57:'PROGRAMN',58:'CFG_2',59:'CFG_1',60:'TDO',61:'TDI',62:'CFG_0',63:'TCK',64:'TMS',65:'GND',66:'VCC',70:'VCCIO3',75:'GND',83:'VCC',85:'GND',86:'VCCIO3',87:'GND',96:'VCCAUX',100:'VCCIO2',101:'GND',109:'VCC',122:'VCCIO1',123:'GND',129:'GND',130:'VCC',131:'GND',132:'VCCAUX',137:'VCCIO0',138:'GND',144:'VCC'}  # Lattice FPGA-SC-02034 rev 3.0 (ECP5U-45). On the 25F, 109 and 144 are NC.
assert len(IO)==98 and not set(IO)&set(DED) and set(IO)|set(DED)==set(range(1,145))
# ---------- signals ----------
ZP=dict(zip(range(1,101),"GND GND GND GND +5V +5V /OWN -5V /SLAVE +12V /CFGOUT /CFGIN GND /C3 CDAC /C1 /OVR XRDY /INT2 -12V A5 /INT6 A6 A4 GND A3 A2 A7 A1 A8 FC0 A9 FC1 A10 FC2 A11 GND A12 A13 /EINT7 A14 /EINT5 A15 /EINT4 A16 /BERR A17 /VPA GND E /VMA A18 /RST A19 /HLT A20 A22 A21 A23 /BR GND /BGACK D15 /BG D14 /DTACK D13 READ D12 /LDS D11 /UDS GND /AS D0 D10 D1 D9 D2 D8 D3 D7 D4 D6 GND D5 GND GND GND GND GND E7M DOE /BUSRST /GBG /EINT1 NC NC GND GND".split()))
assert len(ZP)==100
clean=lambda s:(s[1:]+'_n') if s[0]=='/' else s
inp=[p for p in ZP if clean(ZP[p]) in ['CFGIN_n','BERR_n','RST_n','READ','LDS_n','UDS_n','AS_n','E7M','DOE'] or re.fullmatch(r'A\d+',ZP[p])]
dat=[p for p in ZP if re.fullmatch(r'D\d+',ZP[p])]
assert len(inp)==32 and len(dat)==16
in_names=[clean(ZP[p]) for p in inp]; d_names=[ZP[p] for p in dat]
# Buffer channels run left to right in the same order as the edge fingers above them
# (finger x falls as the pin number rises), and FPGA pins 110..143 then 1..37 run the same way
# with the FPGA turned 90 degrees, so buffer-to-FPGA tracks do not cross.
col=lambda p:-((p-1)//2)
inp_u2=sorted([p for p in inp if p<=43],key=lambda p:(col(p),p)); inp_u3=sorted([p for p in inp if p>43],key=lambda p:(col(p),p))
dat=sorted(dat,key=lambda p:(col(p),p)); assert len(inp_u2)==16 and len(inp_u3)==16
u2_names,u3_names,d_names=[[clean(ZP[p]) for p in q] for q in (inp_u2,inp_u3,dat)]
SIDE=[p for p in range(110,145) if p in IO]+[p for p in range(1,38) if p in IO]
fn=dict(zip(SIDE,['DBUF_OE_n','DBUF_DIR']+['F_'+n for n in d_names+u3_names+u2_names]+['INT2_DRV','F_CFGOUT_n','F_SLAVE_n']))
assert len(SIDE)==53==len(fn)
fn.update({93:'CLK50',105:'LED_CFG',106:'LED_PC'})
# link header order follows the pads of J2 as placed: X12,X13 leftmost
XP=[73,74,76,77,78,79,80,81,82,84,88,89,90,91]
if not ISA:
    for i,p in enumerate(XP): fn[p]=f'X{i}'
else:   # the ISA side takes the link pins, the spare pins of banks 3 and 2, and the free configuration pins
    ISAP='AD15 AD14 AD13 AD12 AD11 AD10 AD9 AD8 AD7 AD6 AD5 AD4 AD3 AD2 AD1 AD0 LE_LO LE_HI SDBUF_OE_n SDBUF_DIR F_BALE F_BCLK F_IOR_n F_IOW_n F_MEMR_n F_MEMW_n F_IOCHRDY F_MEMCS16_n F_IOCS16_n F_SMEMR_n F_SMEMW_n F_REFRESH_n F_RESETDRV XRDY_DRV IRQ_LD_n IRQ_CLK IRQ_D'.split()
    room=[40,39,41,44,45,48,50]+[p for p in range(67,109) if p in IO and p not in(93,105,106)]
    assert len(room)==37==len(ISAP); fn.update(zip(room[7:]+room[:7],ISAP))
fn.update({46:'SPI_MISO',47:'SPI_MOSI',49:'SPI_CS_n'})
for p,n in DED.items():
    fn[p]={'GND':'GND','VCC':'+1V1','VCCAUX':'VCCAUX','NC':None}.get(n,'+3V3' if n.startswith('VCCIO') else n)
fn[62]='GND'; fn[58]='GND'; fn[59]='CFG1'
for p in IO: fn.setdefault(p,None)
# ---------- custom symbols ----------
def iopin(p): nm,b,f=IO[p]; return (str(p),nm+('/'+f if f else ''),'bidirectional')
def bank(*bs): return [iopin(p) for p in sorted(IO) if IO[p][1] in bs]
b8=bank(8); cfg=[(str(p),DED[p],{'CCLK':'bidirectional','INITN':'open_collector','DONE':'open_collector','TDO':'output'}.get(DED[p],'input')) for p in (54,57,55,56,62,59,58,63,64,61,60)]
pw=lambda *n:[(str(p),DED[p],'power_in') for p in sorted(DED) if DED[p] in n]
vio=[(str(p),DED[p],'power_in') for p in sorted(DED) if DED[p].startswith('VCCIO')]
fpga=box('LFE5U-45F-TG144','U',[([],bank(7,6),17.78),(bank(3,2),[],17.78),([],bank(1,0),17.78),(b8,cfg,25.4),
      (pw('VCC')+[None]+pw('VCCAUX')+[None]+vio,pw('GND'),12.7)],'Package_QFP:TQFP-144_20x20mm_P0.5mm')
def b16():
    bA={1:{1:47,2:46,3:44,4:43,5:41,6:40,7:38,8:37},2:{1:36,2:35,3:33,4:32,5:30,6:29,7:27,8:26}}
    bB={1:{1:2,2:3,3:5,4:6,5:8,6:9,7:11,8:12},2:{1:13,2:14,3:16,4:17,5:19,6:20,7:22,8:23}}
    return bA,bB
bA,bB=b16()
L=[];Rr=[]
for g in (1,2):
    L+=[(str(bA[g][i]),f'{g}A{i}','bidirectional') for i in range(1,9)]; Rr+=[(str(bB[g][i]),f'{g}B{i}','bidirectional') for i in range(1,9)]
L+=[None]+[(str(p),n,'input') for p,n in ((1,'1DIR'),(48,'~{1OE}'),(24,'2DIR'),(25,'~{2OE}'))]+[None]*4
Rr+=[None]+[(str(p),'VCC','power_in') for p in (7,18,31,42)]
L=L[:21]+[None]; 
gnds=[(str(p),'GND','power_in') for p in (4,10,15,21,28,34,39,45)]
buf=box('74LVC16245A','U',[(L,Rr,12.7),(gnds,[],7.62)],'Package_SO:TSSOP-48_6.1x12.5mm_P0.5mm')
zor=box('Zorro_II_Edge','J',[([(str(p),ZP[p],'passive') for p in range(1,100,2)],[(str(p),ZP[p],'passive') for p in range(2,101,2)],17.78)])
ED={}
for col,t in dict(A='IOCHCK_n D7 D6 D5 D4 D3 D2 D1 D0 IOCHRDY AEN SA19 SA18 SA17 SA16 SA15 SA14 SA13 SA12 SA11 SA10 SA9 SA8 SA7 SA6 SA5 SA4 SA3 SA2 SA1 SA0',
    B='GND RESETDRV +5V IRQ9 -5V DRQ2 -12V 0WS_n +12V GND SMEMW_n SMEMR_n IOW_n IOR_n DACK3_n DRQ3 DACK1_n DRQ1 REFRESH_n BCLK IRQ7 IRQ6 IRQ5 IRQ4 IRQ3 DACK2_n TC BALE +5V OSC GND',
    C='SBHE_n LA23 LA22 LA21 LA20 LA19 LA18 LA17 MEMR_n MEMW_n D8 D9 D10 D11 D12 D13 D14 D15',
    D='MEMCS16_n IOCS16_n IRQ10 IRQ11 IRQ12 IRQ15 IRQ14 DACK0_n DRQ0 DACK5_n DRQ5 DACK6_n DRQ6 DACK7_n DRQ7 +5V MASTER_n GND').items():
    for i,n in enumerate(t.split(),1): ED[f'{col}{i}']=n
assert len(ED)==98
def side(c,n): return [(f'{c}{i}',ED[f'{c}{i}'],'passive') for i in range(1,n+1)]
isae=box('ISA_AT_Edge','J',[(side('B',31)+[None]+side('D',18),side('A',31)+[None]+side('C',18),15.24)])
LT=[];RT=[]
for g_ in (1,2):
    LT+=[(str(bA[g_][i]),f'{g_}D{i}','input') for i in range(1,9)]; RT+=[(str(bB[g_][i]),f'{g_}Q{i}','tri_state') for i in range(1,9)]
LT+=[None]+[(str(p),n,'input') for p,n in ((48,'1LE'),(1,'~{1OE}'),(25,'2LE'),(24,'~{2OE}'))]; RT+=[None]+[(str(p),'VCC','power_in') for p in (7,18,31,42)]
lat=box('74LVC16373A','U',[(LT,RT,12.7),(gnds,[],7.62)],'Package_SO:TSSOP-48_6.1x12.5mm_P0.5mm')
CUST={'ISA_AT_Edge':isae,'74LVC16373A':lat,'LFE5U-45F-TG144':fpga,'74LVC16245A':buf,'Zorro_II_Edge':zor}
# ---------- netlist (single source) ----------
parts=[]  # ref,lib,name,value,fp,sheet,[(unit,x,y)],{pin:net}
def add(ref,lib,name,val,fp,sheet,places,nets): parts.append(dict(ref=ref,lib=lib,name=name,val=val,fp=fp,sheet=sheet,places=places,nets={str(k):v for k,v in nets.items()}))
g=2.54
add('J1','bridgeboard','Zorro_II_Edge','Zorro II 100-pin edge','bridgeboard:Zorro_II_CardEdge','zorro',[(1,33*g,16*g)],{})
zn={}
for p in ZP:
    n=ZP[p]; c=clean(n)
    zn[p]= 'GND' if n=='GND' else '+5V' if n=='+5V' else 'Z_'+c if (p in inp or p in dat or c in('SLAVE_n','CFGOUT_n','INT2_n') or (ISA and c=='XRDY')) else None
parts[-1]['nets']={str(p):v for p,v in zn.items()}
def bufnets(pairs,dirn,oen):
    n={}
    for i,(f,z) in enumerate(pairs):
        gi,k=i//8+1,i%8+1; n[bA[gi][k]]=f; n[bB[gi][k]]=z
    n.update({1:dirn,24:dirn,48:oen,25:oen}); n.update({p:'+3V3' for p in (7,18,31,42)}); n.update({p:'GND' for p in (4,10,15,21,28,34,39,45)}); return n
fz=lambda names:[('F_'+n,'Z_'+n) for n in names]
FB='Package_SO:TSSOP-48_6.1x12.5mm_P0.5mm'
add('U2','bridgeboard','74LVC16245A','74LVC16245A',FB,'zorro',[(1,75*g,14*g),(2,96*g,17*g)],bufnets(fz(u2_names),'GND','GND'))
add('U3','bridgeboard','74LVC16245A','74LVC16245A',FB,'zorro',[(1,75*g,42*g),(2,96*g,45*g)],bufnets(fz(u3_names),'GND','GND'))
add('U4','bridgeboard','74LVC16245A','74LVC16245A',FB,'zorro',[(1,75*g,70*g),(2,96*g,73*g)],bufnets(fz(d_names),'DBUF_DIR','DBUF_OE_n'))
add('U5','74xx','74LS125','74LVC125A' if ISA else '74AHCT125','Package_SO:SOIC-14_3.9x8.7mm_P1.27mm','zorro',[(1,120*g,18*g),(2,120*g,29*g),(3,120*g,40*g),(4,120*g,51*g),(5,138*g,18*g)],
    {1:'GND',2:'F_SLAVE_n',3:'Z_SLAVE_n',4:'GND',5:'F_CFGOUT_n',6:'Z_CFGOUT_n',10:'GND',9:'GND',8:None,13:'GND',12:'GND',11:None,14:'+3V3' if ISA else '+5V',7:'GND'})
add('Q1','Transistor_FET','BSS138','BSS138','Package_TO_SOT_SMD:SOT-23','zorro',[(1,120*g,64*g)],{1:'INT2_DRV',2:'GND',3:'Z_INT2_n'})
RF='Resistor_SMD:R_0805_2012Metric_Pad1.20x1.40mm_HandSolder'; CF='Capacitor_SMD:C_0805_2012Metric_Pad1.18x1.45mm_HandSolder'
CB='Capacitor_SMD:C_1210_3225Metric_Pad1.33x2.70mm_HandSolder'
rc=[0];cc=[0]
def Rz(v,sheet,x,y,a,b): rc[0]+=1; add(f'R{rc[0]}','Device','R',v,RF,sheet,[(1,x*g,y*g)],{1:a,2:b})
def Cz(v,sheet,x,y,a,b='GND',fp=CF): cc[0]+=1; add(f'C{cc[0]}','Device','C',v,fp,sheet,[(1,x*g,y*g)],{1:a,2:b})
Rz('4.7k','zorro',112,82,'+3V3','F_SLAVE_n'); Rz('4.7k','zorro',119,82,'+3V3','F_CFGOUT_n'); Rz('4.7k','zorro',126,82,'+3V3','DBUF_OE_n')
Rz('4.7k','zorro',133,82,'DBUF_DIR','GND'); Rz('4.7k','zorro',140,82,'INT2_DRV','GND')
for i in range(12): Cz('100n','zorro',18+i*5,100,'+3V3')
Cz('100n','zorro',80,100,'+3V3' if ISA else '+5V'); Cz('47u 10V','zorro',86,100,'+5V',fp=CB)
# FPGA
FU=lambda us:us
add('U1','bridgeboard','LFE5U-45F-TG144','LFE5U-45F-6TG144C','Package_QFP:TQFP-144_20x20mm_P0.5mm','fpga',[(1,22*g,16*g),(2,78*g,16*g),(3,108*g,16*g)],fn)
parts[-1]['more']=[('config',4,58*g,20*g),('power',5,130*g,18*g)]
add('X1','Oscillator','ASV-xxxMHz','50 MHz 3.3V','Oscillator:Oscillator_SMD_Abracon_ASV-4Pin_7.0x5.1mm_HandSoldering','fpga',[(1,30*g,68*g)],{1:'OSC_EN',2:'GND',3:'CLK50_R',4:'+3V3'})
Rz('10k','fpga',18,67,'+3V3','OSC_EN'); Rz('33','fpga',44,68,'CLK50_R','CLK50'); Cz('100n','fpga',52,68,'+3V3')
LD='LED_SMD:LED_0805_2012Metric_Pad1.15x1.40mm_HandSolder'
def Lz(ref,v,x,y,a,k): add(ref,'Device','LED',v,LD,'fpga',[(1,x*g,y*g)],{1:k,2:a})
Rz('1k','fpga',70,66,'LED_CFG','LED1_A'); Lz('D1','configured',74,76,'LED1_A','GND')
Rz('1k','fpga',88,66,'LED_PC','LED2_A'); Lz('D2','ISA active' if ISA else 'PC running',92,76,'LED2_A','GND')
Rz('1k','fpga',106,66,'+3V3','LED3_A'); Lz('D3','3V3 power',110,76,'LED3_A','GND')
if not ISA:
    hx={1:'+3V3',2:'+3V3',19:'GND',20:'GND',9:'GND',10:'GND'}; it=iter(range(14))
    for p in range(1,21):
        if p not in hx: hx[p]=f'X{next(it)}'
    add('J2','Connector_Generic','Conn_02x10_Odd_Even','FPGA link, 3.3V ONLY','Connector_PinHeader_2.54mm:PinHeader_2x10_P2.54mm_Vertical','fpga',[(1,140*g,68*g)],hx)
# config
add('U6','Memory_Flash','W25Q128JVS','W25Q128JVS','Package_SO:SOIC-8_5.23x5.23mm_P1.27mm','config',[(1,112*g,28*g)],{1:'SPI_CS_n',2:'SPI_MISO',3:'FL_WP_n',4:'GND',5:'SPI_MOSI',6:'SPI_CLK',7:'FL_HOLD_n',8:'+3V3'})
Cz('100n','config',128,28,'+3V3')
y=60
for i,(v,a,b) in enumerate([('1k','+3V3','CCLK'),('4.7k','+3V3','PROGRAMN'),('4.7k','+3V3','INITN'),('4.7k','+3V3','DONE'),('4.7k','+3V3','CFG1'),('4.7k','+3V3','SPI_CS_n'),('10k','+3V3','FL_WP_n'),('10k','+3V3','FL_HOLD_n'),('4.7k','+3V3','TMS'),('4.7k','+3V3','TDI'),('4.7k','+3V3','TDO'),('4.7k','TCK','GND'),('33','CCLK','SPI_CLK')]):
    Rz(v,'config',16+i*8,y,a,b)
add('J3','Connector_Generic','Conn_01x06','JTAG','Connector_PinHeader_2.54mm:PinHeader_1x06_P2.54mm_Vertical','config',[(1,140*g,58*g)],{1:'+3V3',2:'GND',3:'TCK',4:'TDI',5:'TDO',6:'TMS'})
add('SW1','Switch','SW_Push','Reload FPGA','Button_Switch_SMD:SW_SPST_B3S-1000','config',[(1,136*g,80*g)],{1:'PROGRAMN',2:'GND'})
# power
SOT='Package_TO_SOT_SMD:SOT-23-5_HandSoldering'; LF='Inductor_SMD:L_Bourns-SRN4018'
for ref,x,en,out,ind,r2,sw,fb in (('U7',24,'+5V','+3V3','L1','22.1k 1%','SW33','FB33'),('U8',76,'+3V3','+1V1','L2','120k 1%','SW11','FB11')):
    add(ref,'Regulator_Switching','TLV62569DBV','TLV62569DBV',SOT,'power',[(1,x*g,22*g)],{1:en,2:'GND',3:sw,4:'+5V',5:fb})
    add(ind,'Device','L','2.2u Isat 3A+',LF,'power',[(1,(x+12)*g,21*g)],{1:sw,2:out})
    Rz('100k 1%','power',x+18,20,out,fb); Rz(r2,'power',x+18,35,fb,'GND')
    Cz('10u 10V','power',x-9,24,'+5V'); Cz('22u 6.3V' if out=='+3V3' else '10u','power',x+24,24,out); cc[0]+=1  # C19, C22 dropped: TLV62569 wants 10-47 uF in total on its output
add('U9','Regulator_Linear','AP2112K-2.5','AP2112K-2.5',SOT,'power',[(1,24*g,46*g)],{1:'+3V3',2:'GND',3:'+3V3',4:None,5:'+2V5'})
Cz('1u','power',13,48,'+3V3'); Cz('10u','power',36,48,'+2V5')
add('FB1','Device','FerriteBead_Small','120R @100MHz','Inductor_SMD:L_0805_2012Metric_Pad1.05x1.20mm_HandSolder','power',[(1,44*g,46*g)],{1:'+2V5',2:'VCCAUX'}); Cz('10u','power',52,48,'VCCAUX')
yy=66
for i in range(6): Cz('100n','power',14+i*5,yy,'+1V1')
for i in range(3): Cz('10u','power',44+i*5,yy,'+1V1')
for i in range(4): Cz('100n','power',62+i*5,yy,'VCCAUX')
for i in range(9): Cz('100n','power',14+i*5,82,'+3V3')
for i in range(7): Cz('10u' if i<1 else '1u','power',62+i*5,82,'+3V3')
for i in range(2): Cz('100n','power',86+i*5,yy,'+1V1')
if ISA:
    I=lambda n:'I_'+n
    add('J4','bridgeboard','ISA_AT_Edge','ISA 16-bit edge','bridgeboard:ISA_AT_CardEdge','isa',[(1,28*g,14*g)],{})
    used_isa=lambda n:n in('IOCHCK_n','IOCHRDY','AEN','RESETDRV','SMEMW_n','SMEMR_n','IOW_n','IOR_n','REFRESH_n','BCLK','TC','BALE','OSC','SBHE_n','MEMR_n','MEMW_n','MEMCS16_n','IOCS16_n','MASTER_n') or re.fullmatch(r'(D|SA|LA|IRQ)\d+|DACK\d_n',n)
    parts[-1]['nets']={k:('GND' if n=='GND' else '+5V' if n=='+5V' else I(n) if used_isa(n) else None) for k,n in ED.items()}
    def lnets(D_,Q_,le):
        n={}
        for i,(d,q) in enumerate(zip(D_,Q_)): gi,k=i//8+1,i%8+1; n[bA[gi][k]]=d; n[bB[gi][k]]=q
        n.update({48:le,25:le,1:'GND',24:'GND'}); n.update({p:'+3V3' for p in (7,18,31,42)}); n.update({p:'GND' for p in (4,10,15,21,28,34,39,45)}); return n
    add('U10','bridgeboard','74LVC16373A','74LVC16373A',FB,'isa',[(1,64*g,14*g),(2,83*g,17*g)],lnets([f'AD{i}' for i in range(16)],[I(f'SA{i}') for i in range(16)],'LE_LO'))
    hi=[('AD1','LA17'),('AD2','LA18'),('AD3','LA19'),('AD4','LA20'),('AD5','LA21'),('AD6','LA22'),('AD7','LA23'),('AD8','SBHE_n'),('AD0','SA16'),('AD1','SA17'),('AD2','SA18'),('AD3','SA19')]   # finger order
    add('U11','bridgeboard','74LVC16373A','74LVC16373A',FB,'isa',[(1,64*g,42*g),(2,83*g,45*g)],lnets([a for a,_ in hi]+['GND']*4,[I(q) for _,q in hi]+[None]*4,'LE_HI'))
    add('U12','bridgeboard','74LVC16245A','74LVC16245A',FB,'isa',[(1,64*g,70*g),(2,83*g,73*g)],bufnets([(f'AD{i}',I(f'D{i}')) for i in [*range(15,7,-1),*range(8)]],'SDBUF_DIR','SDBUF_OE_n'))
    ISAOUT=['BALE','BCLK','IOR_n','IOW_n','MEMR_n','MEMW_n','SMEMR_n','SMEMW_n','REFRESH_n','RESETDRV']
    add('U13','bridgeboard','74LVC16245A','74LVC16245A',FB,'isa',[(1,108*g,14*g),(2,134*g,17*g)],bufnets([({'OSC':'OSC14','TC':'GND','AEN':'GND'}.get(n,'F_'+n),I(n)) for n in 'MEMW_n MEMR_n OSC BALE TC BCLK REFRESH_n IOR_n IOW_n SMEMR_n SMEMW_n AEN RESETDRV'.split()]+[('GND',None)]*3,'+3V3','GND'))
    add('U14','74xx','74LS245','74LVC245A','Package_SO:SOIC-20W_7.5x12.8mm_P1.27mm','isa',[(1,114*g,52*g)],
        {1:'GND',19:'GND',10:'GND',20:'+3V3',2:'F_IOCHRDY',18:I('IOCHRDY'),3:'F_MEMCS16_n',17:I('MEMCS16_n'),4:'F_IOCS16_n',16:I('IOCS16_n'),
         5:None,15:'U14_SPARE',6:None,14:'U14_SPARE',7:None,13:'U14_SPARE',8:None,12:'U14_SPARE',9:None,11:'U14_SPARE'})
    q=lambda i:{0:I('IOCHCK_n')}.get(i, I(f'IRQ{i}') if i in(3,4,5,6,7,9,10,11,12,14,15) else 'GND')
    for ref,y,b,ds,q7 in (('U15',18,8,'IRQ_CH','IRQ_D'),('U16',42,0,'GND','IRQ_CH')):
        add(ref,'74xx','74HC165','74LVC165A','Package_SO:SOIC-16_3.9x9.9mm_P1.27mm','isa2',[(1,30*g,y*g)],{1:'IRQ_LD_n',2:'IRQ_CLK',15:'GND',10:ds,11:q(b),12:q(b+1),13:q(b+2),14:q(b+3),3:q(b+4),4:q(b+5),5:q(b+6),6:q(b+7),9:q7,7:None,8:'GND',16:'+3V3'})
    add('Q2','Transistor_FET','BSS138','BSS138','Package_TO_SOT_SMD:SOT-23','isa2',[(1,60*g,20*g)],{1:'XRDY_DRV',2:'GND',3:'Z_XRDY'})
    add('X2','Oscillator','ASV-xxxMHz','14.31818 MHz 3.3V','Oscillator:Oscillator_SMD_Abracon_ASV-4Pin_7.0x5.1mm_HandSoldering','isa2',[(1,62*g,42*g)],{1:'+3V3',2:'GND',3:'OSC14',4:'+3V3'})
    def Nz(ref,v,x,y,com,p): add(ref,'Device','R_Network08',v,'Resistor_THT:R_Array_SIP9','isa2',[(1,x*g,y*g)],{1:com,**{i+2:n for i,n in enumerate(p)}})
    Nz('RN1','10k','%d'%92 and 92,22,'+5V',[I(f'D{i}') for i in range(8)]); Nz('RN2','10k',112,22,'+5V',[I(f'D{i}') for i in range(8,16)])
    Nz('RN3','10k',92,42,'+5V',[I(f'IRQ{i}') for i in (3,4,5,6,7,9,10,11)]); Nz('RN4','10k',112,42,'+5V',[I('IRQ12'),I('IRQ14'),I('IRQ15'),I('IOCHCK_n'),I('MASTER_n'),I('DACK0_n'),I('DACK1_n'),I('DACK2_n')])
    Nz('RN5','4.7k',92,62,'+3V3',['F_IOR_n','F_IOW_n','F_MEMR_n','F_MEMW_n','F_SMEMR_n','F_SMEMW_n','F_REFRESH_n','F_RESETDRV'])
    for i,(v,a,b_) in enumerate((('4.7k','+3V3','SDBUF_OE_n'),('4.7k','LE_LO','GND'),('4.7k','LE_HI','GND'),('4.7k','F_BALE','GND'),('4.7k','XRDY_DRV','GND'),('1k','+5V',I('IOCHRDY')),('10k','+5V',I('DACK3_n')),('10k','+5V',I('DACK5_n')),('10k','+5V',I('DACK6_n')),('10k','+5V',I('DACK7_n')),('10k','U14_SPARE','GND'))): Rz(v,'isa2',14+i*8,84,a,b_)
    for i in range(20): Cz('100n','isa2',14+i*5,97,'+3V3')
    Cz('47u 10V','isa2',118,84,'+5V',fp=CB); Cz('100n','isa2',124,84,'+5V'); Cz('100n','isa2',130,84,'+5V')
flags=[('+5V',110,66),('GND',118,66),('+3V3',126,66),('+1V1',134,66),('VCCAUX',142,66)]
for i,(n,x,y) in enumerate(flags): add(f'#FLG{i+1:02d}','power','PWR_FLAG','PWR_FLAG','','power',[(1,x*g,y*g)],{1:n})
# ---------- drawing ----------
PWR={'GND','+3V3','+5V','+1V1','+2V5'}
SHEETS=['zorro','fpga','config','power']+(['isa','isa2'] if ISA else []); TIT={'isa':'ISA edge, latches and buffers','isa2':'ISA interrupts, pull-ups, clock','zorro':'Zorro II connector and buffers','fpga':'FPGA I/O and clock','config':'FPGA configuration and JTAG','power':'Power and decoupling'}
root=U(); suid={s:U() for s in SHEETS}
libc={}
def getsym(lib,name):
    k=lib+':'+name
    if k not in libc: libc[k]=requote(CUST[name]) if lib=='bridgeboard' else libsym(lib,name)
    return libc[k]
def pins_of(s,unit):
    o=[]
    for b in s:
        if isinstance(b,list) and b[0]=='symbol':
            u,st=map(int,b[1].rsplit('_',2)[1:])
            if u in(0,unit) and st in(0,1):
                for p in b:
                    if isinstance(p,list) and p[0]=='pin':
                        a=[i for i in p if isinstance(i,list) and i[0]=='at'][0]; nm=[i for i in p if isinstance(i,list) and i[0]=='number'][0][1]
                        o.append((nm,float(a[1]),float(a[2]),int(float(a[3])) if len(a)>3 else 0,p[1]))
    return o
R2=lambda v:round(v,4)
body={s:[] for s in SHEETS}; used={s:{} for s in SHEETS}; pwrn=[0]
def snap(v): return round(round(v/1.27)*1.27,4)
def place(s,ref,lib,name,val,fp,unit,x,y,hideval=False):
    sym=getsym(lib,name); used[s][lib+':'+name]=sym
    e=['symbol',['lib_id',Q(lib+':'+name)],['at',x,y,0],['unit',unit],['in_bom','yes'],['on_board','yes'],['dnp','no'],['uuid',U()]]
    pr={i[1]:i for i in sym if isinstance(i,list) and i[0]=='property'}
    for k,v in (('Reference',ref),('Value',val),('Footprint',fp),('Datasheet','')):
        a=[i for i in pr[k] if isinstance(i,list) and i[0]=='at'][0] if k in pr else ['at','0','0','0']
        px,py=float(a[1]),float(a[2]); jl=None
        if name in('R','C'): px,py,jl=(2.0,1.0 if k=='Reference' else -1.4,'left')
        O={'TLV62569DBV':(-5,8.6),'TLV62569DDC':(-5,8.6),'AP2112K-2.5':(-5,8.6),'W25Q128JVS':(9,9),'ASV-xxxMHz':(6.5,-5.5),'BSS138':(5.5,1.3),'L':(2,1.3),'FerriteBead_Small':(3,1.3),'74LS125':(2,6)}
        if name in O:
            px,py=O[name]; jl='left'; py=py if k=='Reference' else py-2.6
            if name=='74LS125' and unit==5: px,py=8,(1.3 if k=='Reference' else -1.3)
        if name=='LED': px,py=(0,3.2 if k=='Reference' else -3.2)
        h=k in('Footprint','Datasheet') or (k=='Reference' and ref.startswith('#'))or(name=='PWR_FLAG' and k=='Value')
        e.append(prop(k,v,R2(x+px),R2(y-py),h,jl))
    e.append(['instances',['project',Q(PRJ),['path',Q(f'/{root}/{suid[s]}'),['reference',Q(ref)],['unit',unit]]]])
    body[s].append(e)
def wire(s,x1,y1,x2,y2): body[s].append(['wire',['pts',['xy',R2(x1),R2(y1)],['xy',R2(x2),R2(y2)]],['stroke',['width',0],['type','default']],['uuid',U()]])
def glabel(s,n,x,y,rot):
    body[s].append(['global_label',Q(n),['shape','bidirectional'],['at',R2(x),R2(y),rot],['effects',['font',['size','1.27','1.27']],['justify','right' if rot in(180,270) else 'left']],['uuid',U()]])
def power(s,n,x,y): pwrn[0]+=1; place(s,f'#PWR{pwrn[0]:03d}','power',n,n,'',1,x,y)
def draw(p,s,unit,x,y):
    x,y=snap(x),snap(y); sym=getsym(p['lib'],p['name']); place(s,p['ref'],p['lib'],p['name'],p['val'],p['fp'],unit,x,y)
    pp=pins_of(sym,unit); small=p['name'] in('R','C'); seen=set()
    for num,px,py,ang,typ in pp:
        ax,ay=R2(x+px),R2(y-py)
        if num not in p['nets'] : raise SystemExit(f"{p['ref']} pin {num} has no entry")
        p.setdefault('drawn',set()).add(num); n=p['nets'][num]
        if n is None:
            if typ!='no_connect': body[s].append(['no_connect',['at',ax,ay],['uuid',U()]])
            continue
        if (ax,ay) in seen: continue
        seen.add((ax,ay))
        dx,dy={0:(-1,0),180:(1,0),90:(0,1),270:(0,-1)}[ang%360]
        if p['name']=='PWR_FLAG': dx,dy=0,1
        if n in PWR and dy!=0 and ((n=='GND')==(dy>0)): power(s,n,ax,ay); continue
        l=2.54; bx,by=ax+dx*l,ay+dy*l; wire(s,ax,ay,bx,by)
        glabel(s,n,bx,by,{(-1,0):180,(1,0):0,(0,1):270,(0,-1):90}[(dx,dy)])
for p in parts:
    for (u,x,y) in p['places']: draw(p,p['sheet'],u,x,y)
    for (s,u,x,y) in p.get('more',[]): draw(p,s,u,x,y)
    assert p['drawn']==set(p['nets']),(p['ref'],set(p['nets'])^p['drawn'])
def text(s,t,x,y,sz=1.8): body[s].append(['text',Q(t.replace('\n','\\n')),['at',R2(x*g),R2(y*g),0],['effects',['font',['size',sz,sz]],['justify','left','bottom']],['uuid',U()]])
text('zorro','U2, U3: Amiga to card, always on. Their VCC is 3.3 V; the B side accepts 5 V signals.',60,10)
text('zorro','U5 runs from '+('3.3 V: LVC is about 4 ns faster here than AHCT.' if ISA else '5 V.')+' Unused gates have inputs tied to GND.',110,10)
text('zorro','These resistors keep the card silent on the bus\nuntil the FPGA has loaded.',110,73)
text('zorro','4 x 100n at each of U2, U3, U4',18,95); text('zorro','U5 and bulk',78,95)
text('zorro','Unconnected Zorro pins are deliberate. J1 seen from the\ncomponent side, fingers down: pin 2 far right, even pins front, odd pins back.',18,74,1.5)
text('fpga','Banks 7, 6: address and strobes',14,12); text('fpga','Banks 3, 2: clock, LEDs, '+('ISA' if ISA else 'link header'),66,12); text('fpga','Banks 1, 0: data and bus control',98,12)
if not ISA: text('fpga','J2 connects straight to the FPGA. It is NOT 5 V tolerant.',126,59)
text('config','CFG[2:0] = 010: FPGA loads itself from U6 (master SPI, up to 2 bits wide on this package).',16,12)
text('config','Pull-ups per Lattice FPGA-TN-02038. R near U6 clock pin is series termination.',16,52)
text('power','5 V to 3.3 V: 0.6 V x (1 + 100k/22.1k) = 3.31 V',12,12); text('power','5 V to 1.1 V: 0.6 V x (1 + 100k/120k) = 1.10 V. Starts after 3.3 V rises.',66,12)
text('power','3.3 V to 2.5 V, filtered for VCCAUX',12,40); text('power','One 100n beside every FPGA supply pin; larger values spread around the package. Each buck sees 10 to 47 uF in total.',12,60)
if ISA:
    text('isa','74LVC parts run from 3.3 V; their outputs meet ISA (TTL) levels and their inputs accept 5 V.',56,8)
    text('isa','U10, U11 hold the address while AD carries data. U11 also makes LA17-19 from the same bits as SA17-19.',56,11)
    text('isa','DMA is not supported yet: AEN and TC are held low, DACK lines pulled up, DRQ unconnected.',100,66,1.5)
    text('isa2','U15 shifts out first: IRQ15 ... IRQ0. Unused inputs are tied to GND.',14,62); text('isa2','Q2 stretches the Amiga bus cycle while ISA is busy.',52,12)
    text('isa2','The A2000 motherboard already pulls up the ISA strobes, MEMCS16 and IOCS16 (RP705, 4.7k).',84,12,1.5); text('isa2','Keep the ISA bus quiet until the FPGA has loaded',84,55,1.5)
def tb(t,n): return ['title_block',['title',Q(('A2000 ISA prototype: ' if ISA else 'A2000 bridgeboard prototype: ')+t)],['date',Q('2026-12-26')],['rev',Q('A - UNTESTED')],['comment',1,Q('Zorro II / Janus / ISA test card, no 386 fitted' if ISA else 'Zorro II / Janus test card, no 386 fitted')]]
def head(uid): return [['version','20230121'],['generator','eeschema'],['uuid',uid],['paper',Q('A3')]]
for i,s in enumerate(SHEETS):
    ls=['lib_symbols']
    for k,v in used[s].items(): ls.append(['symbol',Q(k)]+v[2:])
    open(OUT+s+'.kicad_sch','w').write(dump(['kicad_sch']+head(U())+[tb(TIT[s],i+2),ls]+body[s]))
rt=['kicad_sch']+head(root)+[tb('overview',1),['lib_symbols']]
for i,s in enumerate(SHEETS):
    X,Y=50.8+(i%2)*139.7,63.5+(i//2)*(66.04 if ISA else 76.2)
    f=lambda k,v,y,j:['property',Q(k),Q(v),['at',X,y,0],['effects',['font',['size','2','2']],['justify','left',j]]]
    rt.append(['sheet',['at',X,Y],['size','101.6','45.72'],['fields_autoplaced'],['stroke',['width','0.1524'],['type','solid']],['fill',['color',0,0,0,'0.0000']],['uuid',suid[s]],f('Sheetname',TIT[s],Y-1,'bottom'),f('Sheetfile',s+'.kicad_sch',Y+46.5,'top'),['instances',['project',Q(PRJ),['path',Q('/'+root),['page',Q(str(i+2))]]]]])
def rtext(t,x,y,sz): rt.append(['text',Q(t.replace('\n','\\n')),['at',x,y,0],['effects',['font',['size',sz,sz]],['justify','left','bottom']],['uuid',U()]])
rtext('Zorro II + ISA prototype card for the A2000 386DX bridgeboard' if ISA else 'Zorro-only prototype card for the A2000 386DX bridgeboard',50.8,38.1,4)
rtext('Sheets connect through global labels. Z_ nets are 5 V Zorro signals; F_ nets are 3.3 V FPGA signals.',50.8,48.3,2.2)
rt.append(['sheet_instances',['path',Q('/'),['page',Q('1')]]])
open(OUT+PRJ+'.kicad_sch','w').write(dump(rt))
open(OUT+'bridgeboard.kicad_sym','w').write(dump(['kicad_symbol_lib',['version','20220914'],['generator','kicad_symbol_editor']]+list(CUST.values())))
open(OUT+'sym-lib-table','w').write('(sym_lib_table\n  (version 7)\n  (lib (name "bridgeboard")(type "KiCad")(uri "${KIPRJMOD}/bridgeboard.kicad_sym")(options "")(descr "Bridgeboard parts"))\n)\n')
open(OUT+'fp-lib-table','w').write('(fp_lib_table\n  (version 7)\n  (lib (name "bridgeboard")(type "KiCad")(uri "${KIPRJMOD}/bridgeboard.pretty")(options "")(descr "Bridgeboard footprints"))\n)\n')
if not os.path.exists(OUT+PRJ+'.kicad_pro'): json.dump({"meta":{"filename":PRJ+".kicad_pro","version":1},"sheets":[[root,""]]+[[suid[s],TIT[s]] for s in SHEETS],"schematic":{},"libraries":{"pinned_footprint_libs":[],"pinned_symbol_libs":[]}},open(OUT+PRJ+'.kicad_pro','w'),indent=2)
# ---------- FPGA constraints from the same table ----------
port={'CLK50':'clk50','DBUF_DIR':'z_dbuf_dir','DBUF_OE_n':'z_dbuf_oe_n','INT2_DRV':'int2_drive','LED_CFG':'led_configured','LED_PC':'led_pc_running','F_READ':'z_read','F_DOE':'z_doe'}
if ISA:
    port['LED_PC']='led_isa'; port.update({f'AD{i}':f'isa_ad[{i}]' for i in range(16)})
    port.update(LE_LO='isa_le_lo',LE_HI='isa_le_hi',SDBUF_OE_n='isa_dbuf_oe_n',SDBUF_DIR='isa_dbuf_dir',XRDY_DRV='xrdy_drive',IRQ_LD_n='irq_ld_n',IRQ_CLK='irq_clk',IRQ_D='irq_d')
    port.update({'F_'+n:'isa_'+n.lower() for n in ISAOUT+['IOCHRDY','MEMCS16_n','IOCS16_n']})
lp=['# Generated from the same table as the schematic, rev A.','BLOCK ASYNCPATHS;','FREQUENCY PORT "clk50" 50 MHZ;']; un=[]
for p in sorted(IO):
    n=fn.get(p); 
    if not n: continue
    m=re.fullmatch(r'F_([AD])(\d+)',n); q=port.get(n) or (f"z_{m[1].lower()}[{m[2]}]" if m else None)
    if not q and n.startswith('F_') and n.endswith('_n') and n!='F_BERR_n': q='z_'+n[2:].lower()
    if q: lp+= [f'LOCATE COMP "{q}" SITE "{p}";',f'IOBUF PORT "{q}" IO_TYPE=LVCMOS33 PULLMODE=NONE'+(' DRIVE=8 SLEWRATE=FAST' if q in('z_slave_n','xrdy_drive') else '')+';']
    else: un.append(f'# pin {p}: {n} is wired but not used by proto_top')
open(HOME+('/isa_proto.lpf' if ISA else '/proto.lpf'),'w').write('\n'.join(lp+un)+'\n')
json.dump({'parts':[{'ref':p['ref'],'nets':p['nets'],'val':p['val'],'fp':p['fp']} for p in parts],'fn':fn},open(B+'/intent.json','w'))
print(len(parts),'parts;',sum(1 for l in lp if 'LOCATE' in l),'pins located')
