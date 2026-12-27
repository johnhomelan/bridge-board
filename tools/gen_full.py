# Schematic, FPGA pin files and BOM for the full card (full/kicad). The symbol and drawing code is gen.py's:
# this file runs its first and last sections and supplies its own parts in between.
import os,re,sys,json,csv,collections
os.environ.pop('CARD',None); HERE=os.path.dirname(os.path.abspath(__file__)); SRC=open(HERE+'/gen.py').read()
M1='# ---------- netlist (single source) ----------'; M2='# ---------- drawing ----------'; M3="text('zorro','U2, U3: Amiga to card"; M4='def tb(t,n):'; M5='# ---------- FPGA constraints'
__file__=HERE+'/gen.py'; exec(SRC[:SRC.index(M1)])
B=os.path.join(ROOT,'build','full'); os.makedirs(B,exist_ok=True); OUT=ROOT+'/full/kicad/'; os.makedirs(OUT+'bridgeboard.pretty',exist_ok=True); PRJ='bridgeboard386'; ISA=True; _n[0]=500000
g=2.54
# ---------- 386DX, 132-pin PGA. Checked pin by pin: Intel 231630-011 and 231746-001, and ardent-tool.com ----------
P386=dict(re.findall(r'(\w+)=(\S+)','''A1=VCC A2=VSS A3=A3 A4=NC A5=VCC A6=VSS A7=VCC A8=ERROR# A9=VSS A10=VCC A11=D/C# A12=M/IO# A13=BE3# A14=VCC B1=VSS B2=A5 B3=A4 B4=NC B5=VSS B6=NC B7=INTR
B8=NMI B9=BUSY# B10=W/R# B11=VSS B12=NC B13=BE2# B14=VSS C1=A8 C2=A7 C3=A6 C4=A2 C5=VCC C6=NC C7=NC C8=PEREQ C9=RESET C10=LOCK# C11=VSS C12=VCC C13=BE1# C14=BS16# D1=A11 D2=A10 D3=A9 D12=VCC D13=NA# D14=HOLD
E1=A14 E2=A13 E3=A12 E12=BE0# E13=NC E14=ADS# F1=A15 F2=VSS F3=VSS F12=CLK2 F13=NC F14=VSS G1=A16 G2=VCC G3=VCC G12=VCC G13=READY# G14=VCC H1=A17 H2=A18 H3=A19 H12=D0 H13=D1 H14=D2 J1=A20 J2=VSS J3=VSS J12=VSS J13=VSS J14=D3
K1=A21 K2=A22 K3=A25 K12=D7 K13=D5 K14=D4 L1=A23 L2=A24 L3=A28 L12=VCC L13=D8 L14=D6 M1=A26 M2=A29 M3=VCC M4=VSS M5=D31 M6=D28 M7=VCC M8=VSS M9=D20 M10=VSS M11=D15 M12=D10 M13=VCC M14=HLDA N1=A27 N2=A31 N3=VSS N4=VCC
N5=D27 N6=D25 N7=VCC N8=D23 N9=D21 N10=D17 N11=D16 N12=D12 N13=D11 N14=D9 P1=A30 P2=VCC P3=D30 P4=D29 P5=D26 P6=VSS P7=D24 P8=VCC P9=D22 P10=D19 P11=D18 P12=D14 P13=D13 P14=VSS'''))
assert len(P386)==132 and sum(v=='VCC' for v in P386.values())==20 and sum(v=='VSS' for v in P386.values())==21 and sum(v=='NC' for v in P386.values())==8
pos=lambda s:[p for p,v in P386.items() if v==s][0]
u386=lambda n,t:(pos(n),re.sub(r'(\w+)#$',r'~{\1}',n),t)
key=lambda p:(p[0],int(p[1:]))
cpu=box('i386DX_PGA132','U',[
 ([u386(f'A{i}','output') for i in range(2,32)],[u386(n,'output') for n in ('BE0#','BE1#','BE2#','BE3#')]+[None]+[u386(n,'output') for n in ('ADS#','W/R#','D/C#','M/IO#','LOCK#','HLDA')]+[None]+
  [u386(n,'input') for n in ('CLK2','RESET','READY#','HOLD','INTR','NMI','NA#','BS16#','BUSY#','ERROR#','PEREQ')],15.24),
 ([u386(f'D{i}','bidirectional') for i in range(32)],[],12.7),
 ([(p,'VCC','power_in') for p in sorted((p for p,v in P386.items() if v=='VCC'),key=key)]+[None]+[(p,'NC','no_connect') for p in sorted((p for p,v in P386.items() if v=='NC'),key=key)],
  [(p,'VSS','power_in') for p in sorted((p for p,v in P386.items() if v=='VSS'),key=key)],10.16)],'bridgeboard:PGA132_Socket')
# ---------- SRAM. Pins read from the drawing in ISSI's data sheet (Dec 2015 and Jul 2016): 36 is VDD, 37 VSS ----------
SRP=dict(zip(range(1,49),'A4 A3 A2 A1 A0 NC CS# IO0 IO1 IO2 IO3 VDD VSS IO4 IO5 IO6 IO7 WE# NC A19 A18 A17 A16 A15 A14 A13 A12 A11 A10 A9 A20 IO8 IO9 IO10 IO11 VDD VSS IO12 IO13 IO14 IO15 LB# UB# OE# A8 A7 A6 A5'.split()))
sp=lambda n:[p for p,v in SRP.items() if v==n][0]
sram=box('IS61WV204816BLL','U',[([(str(sp(f'A{i}')),f'A{i}','input') for i in range(21)]+[None]+[(str(sp(n)),'~{%s}'%n[:-1],'input') for n in ('CS#','OE#','WE#','LB#','UB#')],
  [(str(sp(f'IO{i}')),f'IO{i}','bidirectional') for i in range(16)]+[None]+[(str(p),SRP[p],'power_in') for p in (12,36,13,37)]+[None]+[(str(p),'NC','no_connect') for p in (6,19)],12.7)],'Package_SO:TSOP-I-48_18.4x12mm_P0.5mm')
CUST={**CUST,'i386DX_PGA132':cpu,'IS61WV204816BLL':sram,'74LVCH16245A':[Q('74LVCH16245A') if x=='74LVC16245A' else x for x in json.loads(json.dumps(buf))]}
CUST['74LVCH16245A']=box('74LVCH16245A','U',[(L,Rr,12.7),(gnds,[],7.62)],'Package_SO:TSSOP-48_6.1x12.5mm_P0.5mm')
# ---------- FPGA pins: a list of ports in perimeter order for each chip ----------
b8=[39,40,41,44,45,48,50,51,52]                                # shared with configuration: outputs only
ring=[p for p in list(range(110,145))+list(range(1,38))+list(range(67,109)) if p in IO and p!=93]
v=lambda n,a,b:[f'{n}[{i}]' for i in (range(a,b+1) if b>=a else range(a,b-1,-1))]
cpu_ports=v('ld',31,0)+['lbe_n[3]','lbe_n[2]','lbe_n[1]','lbe_n[0]','sr_oe_n','sr_we_n','sr_a20']+v('la',2,24)+['abuf_oe_n','dbuf_oe_n','dbuf_to_cpu','cpu_a31','cpu_mio','cpu_dc','cpu_wr','cpu_ads_n','cpu_hlda','cpu_clk2_src',
  'cpu_reset','cpu_ready_n','cpu_hold']+v('lk_in',0,5)+v('lk_out',3,5)
cpu_b8=['rtc_scl','rtc_sda','speaker','led_run','cpu_intr','cpu_nmi','lk_out[0]','lk_out[1]','lk_out[2]']
br_ports=v('z_ad',15,0)+['z_dbuf_oe_n','z_dbuf_dir','z_abuf_oe_n']+v('z_ah',23,16)+['z_rst_n','z_as_n','z_uds_n','z_lds_n','z_read','z_doe','z_cfgin_n','z_slave_n','z_cfgout_n','int2_drive']+v('lk_in',0,5)+['jp_n[0]','jp_n[1]','jp_io_n']+v('isa_ad',15,0)+\
  ['isa_le_lo','isa_le_hi','isa_dbuf_oe_n','isa_dbuf_dir','isa_bale','isa_bclk','isa_ior_n','isa_iow_n','isa_memr_n','isa_memw_n','isa_iochrdy','isa_memcs16_n','isa_iocs16_n','isa_smemr_n','isa_smemw_n','isa_refresh_n','isa_resetdrv','isa_aen','isa_tc',
  'isa_dack[0]','isa_dack[1]','isa_dack[2]','sh_d']
br_b8=['led_configured','sh_ld_n','sh_clk']+v('lk_out',0,5)
assert len(ring)==85 and len(cpu_ports)<=85 and len(br_ports)<=85,(len(ring),len(cpu_ports),len(br_ports))
def pinmap(pf,ports,b8p,flash):
    m={93:'clk50'}; m.update(zip(ring,ports)); m.update(zip(b8,b8p)); m.update(flash); return m
CP=pinmap('C',cpu_ports,cpu_b8,{46:'fl_so',47:'fl_si',49:'fl_cs_n'}); BP=pinmap('B',br_ports,br_b8,{})
net=lambda s:re.sub(r'\[(\d+)\]',r'\1',s).upper().replace('_N','_n') if True else s
def nn(pf,port):                                             # net name for a port of FPGA pf
    b=re.sub(r'_n(?=$|\d|\[)','#',port); b=re.sub(r'\[(\d+)\]',r'\1',b).upper()
    b=re.sub(r'#(\d*)$',r'\1_n',b)
    if port=='clk50': return 'CLK50_'+pf
    if port.startswith('lk_'): d=('CB' if (pf=='C')==port.startswith('lk_out') else 'BC'); return f'LK_{d}{port[-2]}'
    return {'FL_SO':'C_MISO','FL_SI':'C_MOSI','FL_CS_n':'C_FCS_n'}.get(b,b)
def fpganets(pf,pm):
    f={}
    for p,n in DED.items(): f[p]={'GND':'GND','VCC':'+1V1','VCCAUX':'VCCAUX','NC':None}.get(n,'+3V3' if n.startswith('VCCIO') else pf+'_'+n)
    f[62]='GND'; f[58]='GND'; f[59]=pf+'_CFG1'
    for p in IO: f[p]=nn(pf,pm[p]) if p in pm else None
    f.update({46:pf+'_MISO',47:pf+'_MOSI',49:pf+'_FCS_n'}); return f
# ---------- parts ----------
parts=[]
def add(ref,lib,name,val,fp,sheet,places,nets): parts.append(dict(ref=ref,lib=lib,name=name,val=val,fp=fp,sheet=sheet,places=places,nets={str(k):v for k,v in nets.items()}))
def bufnets(pairs,d1,o1,d2=None,o2=None):
    n={}
    for i,(f,z) in enumerate(pairs): gi,k=i//8+1,i%8+1; n[bA[gi][k]]=f; n[bB[gi][k]]=z
    n.update({1:d1,48:o1,24:d2 or d1,25:o2 or o1}); n.update({p:'+3V3' for p in (7,18,31,42)}); n.update({p:'GND' for p in (4,10,15,21,28,34,39,45)}); return n
FB='Package_SO:TSSOP-48_6.1x12.5mm_P0.5mm'
RF='Resistor_SMD:R_0805_2012Metric_Pad1.20x1.40mm_HandSolder'; CF='Capacitor_SMD:C_0805_2012Metric_Pad1.18x1.45mm_HandSolder'; CB='Capacitor_SMD:C_1210_3225Metric_Pad1.33x2.70mm_HandSolder'
rc=[0];cc=[0]
def Rz(v,sheet,x,y,a,b): rc[0]+=1; add(f'R{rc[0]}','Device','R',v,RF,sheet,[(1,x*g,y*g)],{1:a,2:b})
def Cz(v,sheet,x,y,a,b='GND',fp=CF): cc[0]+=1; add(f'C{cc[0]}','Device','C',v,fp,sheet,[(1,x*g,y*g)],{1:a,2:b})
def B245(ref,val,sheet,x,y,nets): add(ref,'bridgeboard',val,val,FB,sheet,[(1,x*g,y*g),(2,(x+21)*g,(y+3)*g)],nets)
LD='LED_SMD:LED_0805_2012Metric_Pad1.15x1.40mm_HandSolder'
# -- FPGAs --
FP='Package_QFP:TQFP-144_20x20mm_P0.5mm'
add('U1','bridgeboard','LFE5U-45F-TG144','LFE5U-45F-6TG144C',FP,'fpga1',[(1,22*g,16*g),(2,78*g,16*g),(3,108*g,16*g),(5,140*g,18*g)],fpganets('C',CP)); parts[-1]['more']=[('config',4,34*g,14*g)]
add('U2','bridgeboard','LFE5U-45F-TG144','LFE5U-45F-6TG144C',FP,'fpga2',[(1,22*g,16*g),(2,78*g,16*g),(3,108*g,16*g),(5,140*g,18*g)],fpganets('B',BP)); parts[-1]['more']=[('config',4,34*g,60*g)]
add('X1','Oscillator','ASV-xxxMHz','50 MHz 3.3V','Oscillator:Oscillator_SMD_Abracon_ASV-4Pin_7.0x5.1mm_HandSoldering','fpga1',[(1,30*g,72*g)],{1:'OSC_EN',2:'GND',3:'CLK50_R',4:'+3V3'})
Rz('10k','fpga1',18,71,'+3V3','OSC_EN'); Rz('33','fpga1',44,72,'CLK50_R','CLK50_C'); Rz('33','fpga1',52,72,'CLK50_R','CLK50_B'); Cz('100n','fpga1',60,72,'+3V3')
def Lz(ref,v,sh,x,y,a): add(ref,'Device','LED',v,LD,sh,[(1,x*g,y*g)],{1:'GND',2:a})
Rz('1k','fpga1',78,70,'LED_RUN','LED1_A'); Lz('D1','386 running','fpga1',82,80,'LED1_A'); Rz('1k','fpga1',96,70,'+3V3','LED2_A'); Lz('D2','3V3 power','fpga1',100,80,'LED2_A')
Rz('1k','fpga2',30,72,'LED_CONFIGURED','LED3_A'); Lz('D3','Amiga has configured the card','fpga2',34,82,'LED3_A')
Rz('100','fpga1',118,72,'SPEAKER','SPK'); add('J7','Connector_Generic','Conn_01x02','Piezo speaker','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical','fpga1',[(1,132*g,74*g)],{1:'SPK',2:'GND'})
# speed jumpers
add('JP1','Connector_Generic','Conn_02x02_Odd_Even','386 speed: A = 1-2, B = 3-4','Connector_PinHeader_2.54mm:PinHeader_2x02_P2.54mm_Vertical','fpga2',[(1,76*g,74*g)],{1:'JP0_n',2:'GND',3:'JP1_n',4:'GND'})
Rz('10k','fpga2',50,72,'+3V3','JP0_n'); Rz('10k','fpga2',56,72,'+3V3','JP1_n')
add('JP2','Connector_Generic','Conn_01x02','Fit for Amiga I/O space (no cache)','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical','fpga2',[(1,112*g,74*g)],{1:'JP_IO_n',2:'GND'}); Rz('10k','fpga2',98,72,'+3V3','JP_IO_n')
# -- configuration, once per FPGA --
for pf,y,u,j,s in (('C',14,'U3','J5','SW1'),('B',60,'U4','J6','SW2')):
    add(u,'Memory_Flash','W25Q128JVS','W25Q128JVS','Package_SO:SOIC-8_5.23x5.23mm_P1.27mm','config',[(1,92*g,(y+8)*g)],{1:pf+'_FCS_n',2:pf+'_MISO',3:pf+'_WP_n',4:'GND',5:pf+'_MOSI',6:pf+'_SCK',7:pf+'_HOLD_n',8:'+3V3'})
    Cz('100n','config',108,y+8,'+3V3')
    for i,(vv,a,b) in enumerate([('1k','+3V3',pf+'_CCLK'),('4.7k','+3V3',pf+'_PROGRAMN'),('4.7k','+3V3',pf+'_INITN'),('4.7k','+3V3',pf+'_DONE'),('4.7k','+3V3',pf+'_CFG1'),('4.7k','+3V3',pf+'_FCS_n'),('10k','+3V3',pf+'_WP_n'),('10k','+3V3',pf+'_HOLD_n'),
            ('4.7k','+3V3',pf+'_TMS'),('4.7k','+3V3',pf+'_TDI'),('4.7k',pf+'_TCK','GND'),('33',pf+'_CCLK',pf+'_SCK')]): Rz(vv,'config',16+i*8,y+36,a,b)
    add(j,'Connector_Generic','Conn_01x06','JTAG '+('CPU FPGA' if pf=='C' else 'bridge FPGA'),'Connector_PinHeader_2.54mm:PinHeader_1x06_P2.54mm_Vertical','config',[(1,136*g,(y+8)*g)],{1:'+3V3',2:'GND',3:pf+'_TCK',4:pf+'_TDI',5:pf+'_TDO',6:pf+'_TMS'})
    add(s,'Switch','SW_Push','Reload '+('CPU FPGA' if pf=='C' else 'bridge FPGA'),'Button_Switch_SMD:SW_SPST_B3S-1000','config',[(1,136*g,(y+24)*g)],{1:pf+'_PROGRAMN',2:'GND'})
# -- 386 --
n386={}
for p,s in P386.items():
    if s=='VCC': n386[p]='+5V'
    elif s=='VSS': n386[p]='GND'
    elif s=='NC': n386[p]=None
    elif re.fullmatch(r'A\d+',s): i=int(s[1:]); n386[p]=f'P_{s}' if i<=24 or i==31 else None
    elif re.fullmatch(r'D\d+',s): n386[p]='P_'+s
    else: n386[p]={'READY#':'CPU_READY_n','RESET':'CPU_RESET','HOLD':'CPU_HOLD','INTR':'CPU_INTR','NMI':'CPU_NMI','LOCK#':None}.get(s,'P_'+s.replace('/','').replace('#','_n'))
add('U5','bridgeboard','i386DX_PGA132','386DX in 132-pin PGA socket','bridgeboard:PGA132_Socket','cpu',[(1,34*g,14*g),(2,82*g,14*g),(3,118*g,14*g)],n386)
# control outputs of the 386, always buffered; A31 tells the reset vector from low memory
add('U6','74xx','74LS245','74LVC245A','Package_SO:SOIC-20W_7.5x12.8mm_P1.27mm','cpu',[(1,34*g,66*g)],{1:'GND',19:'GND',10:'GND',20:'+3V3',2:'CPU_ADS_n',18:'P_ADS_n',3:'CPU_WR',17:'P_WR_n',4:'CPU_DC',16:'P_DC_n',5:'CPU_MIO',15:'P_MIO_n',
    6:'CPU_HLDA',14:'P_HLDA',7:'CPU_A31',13:'P_A31',8:None,12:'U6_SPARE',9:None,11:'U6_SPARE'})
add('U7','74xGxx','74AHCT1G125','74AHCT1G125','Package_TO_SOT_SMD:SOT-23-5_HandSoldering','cpu',[(1,82*g,62*g)],{1:'GND',2:'CPU_CLK2_SRC',3:'GND',4:'CLK2_R',5:'+5V'})
Rz('33','cpu',98,62,'CLK2_R','P_CLK2'); Rz('10k','cpu',60,66,'U6_SPARE','GND')
for i,(vv,a,b) in enumerate((('10k','+5V','P_ADS_n'),('10k','+5V','P_NA_n'),('10k','+5V','P_BS16_n'),('10k','+5V','P_BUSY_n'),('10k','+5V','P_ERROR_n'),('10k','P_PEREQ','GND'),('10k','+5V','P_WR_n'),('10k','+5V','P_DC_n'),('10k','+5V','P_MIO_n'),('10k','P_HLDA','GND'),
    ('4.7k','+3V3','CPU_RESET'),('4.7k','+3V3','CPU_READY_n'),('4.7k','CPU_HOLD','GND'),('4.7k','CPU_INTR','GND'),('4.7k','CPU_NMI','GND'),('4.7k','CPU_CLK2_SRC','GND'))): Rz(vv,'cpu',16+i*8,88,a,b)
for i in range(10): Cz('100n','cpu',16+i*6,104,'+5V')
Cz('47u 10V','cpu',80,104,'+5V',fp=CB); Cz('47u 10V','cpu',88,104,'+5V',fp=CB); Cz('100n','cpu',96,104,'+5V'); Cz('100n','cpu',102,104,'+3V3')
# -- 386 bus buffers --
ab=[(f'LA{i}',f'P_A{i}') for i in range(2,25)]+[(f'LBE{i}_n',f'P_BE{i}_n') for i in range(4)]
B245('U8','74LVCH16245A','membuf',30,14,bufnets(ab[:16],'GND','ABUF_OE_n')); B245('U9','74LVCH16245A','membuf',30,46,bufnets(ab[16:]+[(None,'U9_SPARE')]*5,'GND','ABUF_OE_n'))
B245('U10','74LVCH16245A','membuf',90,14,bufnets([(f'LD{i}',f'P_D{i}') for i in range(16)],'DBUF_TO_CPU','DBUF_OE_n')); B245('U11','74LVCH16245A','membuf',90,46,bufnets([(f'LD{i}',f'P_D{i}') for i in range(16,32)],'DBUF_TO_CPU','DBUF_OE_n'))
for i,(vv,a,b) in enumerate((('4.7k','+3V3','ABUF_OE_n'),('4.7k','+3V3','DBUF_OE_n'),('4.7k','DBUF_TO_CPU','GND'),('10k','U9_SPARE','GND'))): Rz(vv,'membuf',16+i*8,84,a,b)
for i in range(16): Cz('100n','membuf',16+i*6,100,'+3V3')
# -- SRAM --
for k,(ref,x,y,hi,bk) in enumerate((('U12',22,14,0,0),('U13',58,14,1,0),('U14',94,14,0,1),('U15',130,14,1,1),('U34',22,54,0,2),('U35',58,54,1,2),('U36',94,54,0,3),('U37',130,54,1,3))):
    n={}
    for p,s in SRP.items():
        if s=='VDD': n[p]='+3V3'
        elif s=='VSS': n[p]='GND'
        elif s=='NC': n[p]=None
        elif s[0]=='A': i=int(s[1:]); n[p]='SR_A20' if i==18 else f'LA{i+2}'
        elif s[:2]=='IO': n[p]=f'LD{int(s[2:])+16*hi}'
        else: n[p]={'CS#':f'SR_CE{bk}_n','OE#':'SR_OE_n','WE#':'SR_WE_n','LB#':f'LBE{2*hi}_n','UB#':f'LBE{2*hi+1}_n'}[s]
    add(ref,'bridgeboard','IS61WV204816BLL','IS61WV204816BLL-10TLI'+('' if bk==0 else f' (for {8*bk+8} MB)'),'Package_SO:TSOP-I-48_18.4x12mm_P0.5mm','sram',[(1,x*g,y*g)],n)
add('U33','74xx','74LS139','74LVC139A','Package_SO:SOIC-16_3.9x9.9mm_P1.27mm','sram',[(1,28*g,94*g),(2,56*g,94*g),(3,76*g,94*g)],{1:'GND',2:'LA23',3:'LA24',4:'SR_CE0_n',5:'SR_CE1_n',6:'SR_CE2_n',7:'SR_CE3_n',8:'GND',
    15:'GND',14:'GND',13:'GND',12:None,11:None,10:None,9:None,16:'+3V3'})
for i,s in enumerate(('SR_OE_n','SR_WE_n')): Rz('4.7k','sram',88+i*8,92,'+3V3',s)
for i in range(17): Cz('100n','sram',14+i*5.4,108,'+3V3')
# -- Zorro --
add('J1','bridgeboard','Zorro_II_Edge','Zorro II 100-pin edge','bridgeboard:Zorro_II_CardEdge','zorro',[(1,33*g,16*g)],{})
ZC=['RST_n','AS_n','UDS_n','LDS_n','READ','DOE','CFGIN_n']; zn={}
for p in ZP:
    n=ZP[p]; c=clean(n); zn[p]='GND' if n=='GND' else '+5V' if n=='+5V' else 'ZS_'+c if (c in ZC or c in('SLAVE_n','CFGOUT_n','INT2_n') or re.fullmatch(r'A([1-9]|1\d|2[0-3])|D\d+',c)) else None
parts[-1]['nets']={str(p):vv for p,vv in zn.items()}
B245('U16','74LVC16245A','zorro',75,14,bufnets([(f'Z_AD{i}',f'ZS_A{i}') for i in range(1,16)]+[('Z_AD0','Z_SPARE')],'GND','Z_ABUF_OE_n'))
B245('U17','74LVC16245A','zorro',75,42,bufnets([(f'Z_AH{i}',f'ZS_A{i}') for i in range(16,24)]+[('Z_'+n,'ZS_'+n) for n in ZC]+[(None,'Z_SPARE')],'GND','GND'))
B245('U18','74LVC16245A','zorro',75,70,bufnets([(f'Z_AD{i}',f'ZS_D{i}') for i in range(16)],'Z_DBUF_DIR','Z_DBUF_OE_n'))
add('U19','74xx','74LS125','74LVC125A','Package_SO:SOIC-14_3.9x8.7mm_P1.27mm','zorro',[(1,120*g,18*g),(2,120*g,29*g),(3,120*g,40*g),(4,120*g,51*g),(5,138*g,18*g)],
    {1:'GND',2:'Z_SLAVE_n',3:'ZS_SLAVE_n',4:'GND',5:'Z_CFGOUT_n',6:'ZS_CFGOUT_n',10:'GND',9:'GND',8:None,13:'GND',12:'GND',11:None,14:'+3V3',7:'GND'})
add('Q1','Transistor_FET','BSS138','BSS138','Package_TO_SOT_SMD:SOT-23','zorro',[(1,120*g,64*g)],{1:'INT2_DRIVE',2:'GND',3:'ZS_INT2_n'})
for i,(a,b) in enumerate((('+3V3','Z_SLAVE_n'),('+3V3','Z_CFGOUT_n'),('+3V3','Z_DBUF_OE_n'),('+3V3','Z_ABUF_OE_n'),('Z_DBUF_DIR','GND'),('INT2_DRIVE','GND'))): Rz('4.7k','zorro',110+i*7,82,a,b)
Rz('10k','zorro',152,82,'Z_SPARE','GND')
for i in range(13): Cz('100n','zorro',18+i*5,102,'+3V3')
Cz('47u 10V','zorro',88,102,'+5V',fp=CB)
# -- ISA --
I=lambda n:'I_'+n
add('J4','bridgeboard','ISA_AT_Edge','ISA 16-bit edge','bridgeboard:ISA_AT_CardEdge','isa',[(1,28*g,14*g)],{})
used_isa=lambda n:n in('IOCHCK_n','IOCHRDY','AEN','RESETDRV','SMEMW_n','SMEMR_n','IOW_n','IOR_n','REFRESH_n','BCLK','TC','BALE','OSC','SBHE_n','MEMR_n','MEMW_n','MEMCS16_n','IOCS16_n','MASTER_n') or re.fullmatch(r'(D|SA|LA|IRQ|DRQ)\d+|DACK\d_n',n)
parts[-1]['nets']={k:('GND' if n=='GND' else '+5V' if n=='+5V' else I(n) if used_isa(n) else None) for k,n in ED.items()}
AD=lambda i:f'ISA_AD{i}'
def lnets(D_,Q_,le):
    n={}
    for i,(d,q) in enumerate(zip(D_,Q_)): gi,k=i//8+1,i%8+1; n[bA[gi][k]]=d; n[bB[gi][k]]=q
    n.update({48:le,25:le,1:'GND',24:'GND'}); n.update({p:'+3V3' for p in (7,18,31,42)}); n.update({p:'GND' for p in (4,10,15,21,28,34,39,45)}); return n
add('U20','bridgeboard','74LVC16373A','74LVC16373A',FB,'isa',[(1,64*g,14*g),(2,85*g,17*g)],lnets([AD(i) for i in range(16)],[I(f'SA{i}') for i in range(16)],'ISA_LE_LO'))
hi=[(1,'LA17'),(2,'LA18'),(3,'LA19'),(4,'LA20'),(5,'LA21'),(6,'LA22'),(7,'LA23'),(8,'SBHE_n'),(0,'SA16'),(1,'SA17'),(2,'SA18'),(3,'SA19')]
add('U21','bridgeboard','74LVC16373A','74LVC16373A',FB,'isa',[(1,64*g,42*g),(2,85*g,45*g)],lnets([AD(a) for a,_ in hi]+['GND']*4,[I(q) for _,q in hi]+[None]*4,'ISA_LE_HI'))
B245('U22','74LVC16245A','isa',64,70,bufnets([(AD(i),I(f'D{i}')) for i in [*range(15,7,-1),*range(8)]],'ISA_DBUF_DIR','ISA_DBUF_OE_n'))
B245('U23','74LVC16245A','isa',112,14,bufnets([('OSC14' if n=='OSC' else 'ISA_'+n,I(n)) for n in 'MEMW_n MEMR_n OSC BALE TC BCLK REFRESH_n IOR_n IOW_n SMEMR_n SMEMW_n AEN RESETDRV'.split()]+[('U23_SPARE',None)]*3,'+3V3','GND'))
add('U24','74xx','74LS245','74LVC245A','Package_SO:SOIC-20W_7.5x12.8mm_P1.27mm','isa',[(1,114*g,54*g)],{1:'GND',19:'GND',10:'GND',20:'+3V3',2:'ISA_IOCHRDY',18:I('IOCHRDY'),3:'ISA_MEMCS16_n',17:I('MEMCS16_n'),4:'ISA_IOCS16_n',16:I('IOCS16_n'),
    5:None,15:'U24_SPARE',6:None,14:'U24_SPARE',7:None,13:'U24_SPARE',8:None,12:'U24_SPARE',9:None,11:'U24_SPARE'})
add('U25','74xx','74LS138','74AHCT138','Package_SO:SOIC-16_3.9x9.9mm_P1.27mm','isa',[(1,114*g,80*g)],{1:'ISA_DACK0',2:'ISA_DACK1',3:'ISA_DACK2',4:'GND',5:'GND',6:'+5V',8:'GND',16:'+5V',
    15:I('DACK0_n'),14:I('DACK1_n'),13:I('DACK2_n'),12:I('DACK3_n'),11:None,10:I('DACK5_n'),9:I('DACK6_n'),7:I('DACK7_n')})
line=lambda i:{0:I('IOCHCK_n')}.get(i, I(f'IRQ{i}') if i in(3,4,5,6,7,9,10,11,12,14,15) else 'GND'); drq=lambda i:'GND' if i==4 else I(f'DRQ{i}')
for ref,x,f,ds,q7 in (('U26',24,[drq(i) for i in range(8)],'SH_IRQ_HI','SH_D'),('U27',50,[line(i) for i in range(8,16)],'SH_IRQ_LO','SH_IRQ_HI'),('U28',76,[line(i) for i in range(8)],'GND','SH_IRQ_LO')):
    add(ref,'74xx','74HC165','74LVC165A','Package_SO:SOIC-16_3.9x9.9mm_P1.27mm','isa2',[(1,x*g,24*g)],{1:'SH_LD_n',2:'SH_CLK',15:'GND',10:ds,11:f[0],12:f[1],13:f[2],14:f[3],3:f[4],4:f[5],5:f[6],6:f[7],9:q7,7:None,8:'GND',16:'+3V3'})
add('X2','Oscillator','ASV-xxxMHz','14.31818 MHz 3.3V','Oscillator:Oscillator_SMD_Abracon_ASV-4Pin_7.0x5.1mm_HandSoldering','isa2',[(1,104*g,24*g)],{1:'+3V3',2:'GND',3:'OSC14',4:'+3V3'})
def Nz(ref,vv,x,y,com,p): add(ref,'Device','R_Network08',vv,'Resistor_THT:R_Array_SIP9','isa2',[(1,x*g,y*g)],{1:com,**{i+2:n for i,n in enumerate(p)}})
Nz('RN1','10k',24,54,'+5V',[I(f'D{i}') for i in range(8)]); Nz('RN2','10k',46,54,'+5V',[I(f'D{i}') for i in range(8,16)]); Nz('RN3','10k',68,54,'+5V',[I(f'IRQ{i}') for i in (3,4,5,6,7,9,10,11)])
Nz('RN4','10k',90,54,'+5V',[I('IRQ12'),I('IRQ14'),I('IRQ15'),I('IOCHCK_n'),I('MASTER_n'),None,None,None])
Nz('RN5','4.7k',112,54,'+3V3',['ISA_IOR_n','ISA_IOW_n','ISA_MEMR_n','ISA_MEMW_n','ISA_SMEMR_n','ISA_SMEMW_n','ISA_REFRESH_n','ISA_RESETDRV']); Nz('RN6','10k',134,54,'GND',[I(f'DRQ{i}') for i in (0,1,2,3,5,6,7)]+[None])
for i,(vv,a,b) in enumerate((('4.7k','+3V3','ISA_DBUF_OE_n'),('4.7k','ISA_LE_LO','GND'),('4.7k','ISA_LE_HI','GND'),('4.7k','ISA_BALE','GND'),('4.7k','ISA_AEN','GND'),('4.7k','ISA_TC','GND'),('4.7k','+3V3','ISA_DACK2'),('4.7k','ISA_DACK0','GND'),('4.7k','ISA_DACK1','GND'),
    ('1k','+5V',I('IOCHRDY')),('10k','U24_SPARE','GND'),('10k','U23_SPARE','GND'))): Rz(vv,'isa2',16+i*8,80,a,b)
for i in range(21): Cz('100n','isa2',14+i*6-(66 if i>10 else 0),92+(10 if i>10 else 0),'+3V3')
Cz('100n','isa2',92,92,'+5V'); Cz('100n','isa2',98,92,'+5V'); Cz('47u 10V','isa2',104,92,'+5V',fp=CB)
# -- clock chip --
add('U29','Timer_RTC','MCP7940N-xSN','MCP7940N-I/SN','Package_SO:SOIC-8_3.9x4.9mm_P1.27mm','power',[(1,108*g,48*g)],{1:'RTC_X1',2:'RTC_X2',3:'VBAT',4:'GND',5:'RTC_SDA',6:'RTC_SCL',7:None,8:'+3V3'})
add('Y1','Device','Crystal','32.768 kHz, 6-9 pF','Crystal:Crystal_DS26_D2.0mm_L6.0mm_Horizontal','power',[(1,92*g,52*g)],{1:'RTC_X1',2:'RTC_X2'}); Cz('10p C0G','power',86,58,'RTC_X1'); Cz('10p C0G','power',98,58,'RTC_X2')
add('BT1','Device','Battery_Cell','CR2032','Battery:BatteryHolder_Keystone_3002_1x2032','power',[(1,132*g,50*g)],{1:'BAT',2:'GND'}); Rz('1k','power',124,46,'BAT','VBAT'); Cz('100n','power',122,56,'VBAT'); Cz('100n','power',128,56,'+3V3')
Rz('4.7k','power',138,46,'+3V3','RTC_SCL'); Rz('4.7k','power',144,46,'+3V3','RTC_SDA')
# -- power --
SOT='Package_TO_SOT_SMD:SOT-23-5_HandSoldering'
for ref,x,en,out,ind,r2,sw,fb in (('U30',24,'+5V','+3V3','L1','22.1k 1%','SW33','FB33'),('U31',76,'+3V3','+1V1','L2','120k 1%','SW11','FB11')):
    add(ref,'Regulator_Switching','TLV62569DBV','TLV62569DBV',SOT,'power',[(1,x*g,20*g)],{1:en,2:'GND',3:sw,4:'+5V',5:fb}); add(ind,'Device','L','2.2u Isat 3A+','Inductor_SMD:L_Bourns-SRN4018','power',[(1,(x+12)*g,19*g)],{1:sw,2:out})
    Rz('100k 1%','power',x+18,18,out,fb); Rz(r2,'power',x+18,33,fb,'GND'); Cz('10u 10V','power',x-9,22,'+5V'); Cz('22u 6.3V' if out=='+3V3' else '10u','power',x+24,22,out)
add('U32','Regulator_Linear','AP2112K-2.5','AP2112K-2.5',SOT,'power',[(1,24*g,46*g)],{1:'+3V3',2:'GND',3:'+3V3',4:None,5:'+2V5'}); Cz('1u','power',13,48,'+3V3'); Cz('10u','power',36,48,'+2V5')
add('FB1','Device','FerriteBead_Small','120R @100MHz','Inductor_SMD:L_0805_2012Metric_Pad1.05x1.20mm_HandSolder','power',[(1,44*g,46*g)],{1:'+2V5',2:'VCCAUX'}); Cz('10u','power',52,48,'VCCAUX')
for k,y in ((0,74),(1,90)):
    for i in range(8): Cz('100n','power',14+i*5,y,'+1V1')
    Cz('10u','power',54,y,'+1V1')
    for i in range(4): Cz('100n','power',62+i*5,y,'VCCAUX')
    for i in range(9): Cz('100n','power',84+i*5,y,'+3V3')
    for i in range(2): Cz('1u','power',130+i*5,y,'+3V3')
for i,(n,x,y) in enumerate([('+5V',112,16),('GND',119,16),('+3V3',126,16),('+1V1',133,16),('VCCAUX',140,16),('VBAT',147,16)]): add(f'#FLG{i+1:02d}','power','PWR_FLAG','PWR_FLAG','','power',[(1,x*g,y*g)],{1:n})
# ---------- drawing, by gen.py ----------
D=SRC[SRC.index(M2):SRC.index(M3)]
a=D.index("SHEETS=["); b=D.index('\n',a)
D=D[:a]+'''SHEETS=['cpu','membuf','sram','fpga1','fpga2','config','zorro','isa','isa2','power']
TIT=dict(cpu='386DX socket and control signals',membuf='386 address and data buffers',sram='SRAM',fpga1='CPU FPGA',fpga2='Bridge FPGA: Amiga and ISA',config='FPGA configuration and JTAG',
  zorro='Zorro II connector and buffers',isa='ISA edge, latches, buffers, DACK',isa2='ISA interrupts, DMA requests',power='Power and battery-backed clock')
'''+D[b+1:]
exec(D)
text('cpu','386 inputs from the FPGA are TTL level and take 3.3 V. CLK2 is the exception: it needs 3.7 V, so U7 runs from 5 V.',60,50,1.6); text('cpu','A25 to A30 are not decoded. LOCK# is not needed. No 387: ERROR# and BUSY# high, PEREQ low.',60,53,1.6)
text('cpu','Pull-ups hold ADS# and the cycle type while the 386 floats its bus. Lower row: safe levels until the FPGA has loaded.',14,78,1.6)
text('membuf','LVCH parts hold a floating bus at its last level. U8, U9: 386 to card only. U10, U11 turn round.',30,9)
text('sram','Zero wait states to 25 MHz, one at 33 MHz. A20 comes from the FPGA (the A20 gate).',14,9); text('sram','Fit chips in pairs, in order: U12+U13 8 MB, U14+U15 16 MB, U34+U35 24 MB, U36+U37 32 MB. The card counts them at power-up.',14,49)
text('fpga1','CLK2 = 32, 40, 50 or 66.7 MHz from the PLL; everything else keeps time from X1.',14,64); text('fpga2','JP1: none 16 MHz, A 20 MHz, B 25 MHz, A+B 33 MHz (also for a 40 MHz part). Read at power-up.',44,66,1.6); text('fpga2','JP2: see full/README.md, Accelerators and caches.',94,66,1.6)
text('config','CFG[2:0] = 010: each FPGA loads itself from its own flash. U3 also holds the BIOS, from 200000.',16,9)
text('zorro','U16 is off while U18 drives the shared lines: A1-A15 and D0-D15 take turns.',60,10); text('zorro','These resistors keep the card silent on the bus until the FPGA has loaded.',104,72,1.5)
text('zorro','J1 seen from the component side, fingers down: pin 2 far right, even pins front, odd pins back.',18,74,1.5)
text('isa','U20, U21 hold the address while AD carries data.',56,9); text('isa','U25: code 4 selects no channel, and is what the resistors give before the FPGA has loaded.',94,71,1.5)
text('isa2','Shift order: DRQ7 ... DRQ0, IRQ15 ... IRQ0 (bit 0 is IOCHCK). Unused inputs are tied to GND.',14,11); text('isa2','DMA request lines rest low.',126,48,1.5)
text('power','3.31 V',12,10); text('power','1.10 V, starts after 3.3 V',64,10); text('power','2.5 V for VCCAUX',12,40); text('power','Clock chip: wired, not used by the logic yet',86,36); text('power','Upper row: U1. Lower row: U2. One 100n beside each supply pin. Each buck sees 10 to 47 uF in total.',12,64)
E1=SRC[SRC.index(M4):SRC.index(M5)]
E1=E1.replace("('A2000 ISA prototype: ' if ISA else 'A2000 bridgeboard prototype: ')","'A2000 386DX bridgeboard: '").replace("'Zorro II / Janus / ISA test card, no 386 fitted' if ISA","'Zorro II / Janus / ISA / 386DX' if ISA").replace("Q('2026-12-26')","Q('2026-12-27')")
E1=E1.replace("'Zorro II + ISA prototype card for the A2000 386DX bridgeboard' if ISA","'386DX bridgeboard for the Amiga 2000' if ISA").replace("Sheets connect through global labels. Z_ nets are 5 V Zorro signals; F_ nets are 3.3 V FPGA signals.","Sheets connect through global labels. 5 V side: ZS_ Zorro slot, I_ ISA slot, P_ 386. Everything else is 3.3 V.")
E1=E1.replace("X,Y=50.8+(i%2)*139.7,63.5+(i//2)*(66.04 if ISA else 76.2)","X,Y=25.4+(i%3)*127.0,63.5+(i//3)*55.88").replace("['size','101.6','45.72']","['size','101.6','38.1']").replace("Y+46.5","Y+38.9")
exec(E1)
# ---------- pin files, BOM, record for the checks ----------
FAST={'sr_oe_n','sr_we_n','sr_a20','cpu_ready_n','cpu_clk2_src','dbuf_oe_n','dbuf_to_cpu','abuf_oe_n','z_slave_n'}
for t,pm,top in (('cpu',CP,['FREQUENCY PORT "clk50" 50.0 MHZ;','FREQUENCY NET "clk" 66.7 MHZ;']),('bridge',BP,['FREQUENCY PORT "clk50" 50.0 MHZ;'])):
    l=['# Generated with the schematic by tools/gen_full.py.']+top
    for p in sorted(pm):
        q=pm[p]; l+=[f'LOCATE COMP "{q}" SITE "{p}";',f'IOBUF PORT "{q}" IO_TYPE=LVCMOS33 PULLMODE='+('DOWN' if q.startswith('lk_in') else 'UP' if q.startswith('jp_') else 'NONE')+(' DRIVE=8 SLEWRATE=FAST' if q in FAST else '')+';']
    open(ROOT+f'/full/{t}.lpf','w').write('\n'.join(l)+'\n')
G=collections.OrderedDict()
for p in parts:
    if p['ref'][0]!='#': G.setdefault((p['val'],p['fp']),[]).append(p['ref'])
with open(OUT+'bom.csv','w',newline='') as f:
    w=csv.writer(f,lineterminator='\n'); w.writerow(['Qty','Value','References','Footprint'])
    for (vv,fp),r in G.items(): w.writerow([len(r),vv,' '.join(r),fp])
json.dump({'parts':[{'ref':p['ref'],'nets':p['nets'],'val':p['val'],'fp':p['fp']} for p in parts],'cpu':CP,'bridge':BP},open(B+'/intent.json','w'))
print(len([p for p in parts if p['ref'][0]!='#']),'parts;',len(CP),'and',len(BP),'FPGA pins used')
