# Schematic, FPGA pin files and BOM for the full card (full/kicad). The symbol and drawing code is gen.py's:
# this file runs its first and last sections and supplies its own parts in between.
import os,re,sys,json,csv,collections
os.environ.pop('CARD',None); HERE=os.path.dirname(os.path.abspath(__file__)); SRC=open(HERE+'/gen.py').read()
M1='# ---------- netlist (single source) ----------'; M2='# ---------- drawing ----------'; M3="text('zorro','U2, U3: Amiga to card"; M4='def tb(t,n):'; M5='# ---------- FPGA constraints'
__file__=HERE+'/gen.py'; exec(SRC[:SRC.index(M1)])
B=os.path.join(ROOT,'build','full'); os.makedirs(B,exist_ok=True); OUT=ROOT+'/full/kicad/'; os.makedirs(OUT+'bridgeboard.pretty',exist_ok=True); PRJ='bridgeboard486'; ISA=True; _n[0]=500000
g=2.54
# ---------- 486, 168-pin PGA: AMD 20736B table 1.2; check_full.py compares it with the drawing in 1.1 of the same data sheet ----------
P486=dict((q,n) for n,q in re.findall(r'(\S+?):(\w+)','''A2:Q14 A3:R15 A4:S16 A5:Q12 A6:S15 A7:Q13 A8:R13 A9:Q11 A10:S13 A11:R12 A12:S7 A13:Q10 A14:S5 A15:R7 A16:Q9 A17:Q3 A18:R5 A19:Q4 A20:Q8 A21:Q5 A22:Q7 A23:S3 A24:Q6 A25:R2 A26:S2 A27:S1 A28:R1 A29:P2 A30:P3 A31:Q1
D0:P1 D1:N2 D2:N1 D3:H2 D4:M3 D5:J2 D6:L2 D7:L3 D8:F2 D9:D1 D10:E3 D11:C1 D12:G3 D13:D2 D14:K3 D15:F3 D16:J3 D17:D3 D18:C2 D19:B1 D20:A1 D21:B2 D22:A2 D23:A4 D24:A6 D25:B6 D26:C7 D27:C6 D28:C8 D29:A8 D30:C9 D31:B8
A20M#:D15 ADS#:S17 AHOLD:A17 BE0#:K15 BE1#:J16 BE2#:J15 BE3#:F17 BLAST#:R16 BOFF#:D17 BRDY#:H15 BREQ:Q15 BS8#:D16 BS16#:C17 CACHE#:B12 CLK:C3 CLKMUL:R17 D/C#:M15 DP0:N3 DP1:F1 DP2:H3 DP3:A5 EADS#:B17 FERR#:C14 FLUSH#:C15 HITM#:A12 HLDA:P15 HOLD:E15
IGNNE#:A15 INTR:A16 INV:A10 KEN#:F15 LOCK#:N15 M/IO#:N16 NMI:B15 PCD:J17 PCHK#:Q17 PLOCK#:Q16 PWT:L15 RDY#:F16 RESET:C16 SMI#:B10 SMIACT#:C12 SRESET:C10 STPCLK#:G15 UP#:C11 VOLDET:S4 WB/WT#:B13 W/R#:N17 TCK:A3 TDI:A14 TDO:B16 TMS:B14 NC:A13 NC:C13 VCC5:J1
'''+' '.join('VCC:'+q for q in 'B7 B9 B11 C4 C5 E2 E16 G2 G16 H16 K2 K16 L16 M2 M16 P16 R3 R6 R8 R9 R10 R11 R14'.split())+' '+' '.join('VSS:'+q for q in 'A7 A9 A11 B3 B4 B5 E1 E17 G1 G17 H1 H17 K1 K17 L1 L17 M1 M17 P17 Q2 R4 S6 S8 S9 S10 S11 S12 S14'.split())))
assert len(P486)==168 and all(c in 'ABCDEFGHJKLMNPQRS' and 1<=int(q)<=17 for c,q in ((p[0],p[1:]) for p in P486))
pos=lambda s:[p for p,v in P486.items() if v==s][0]
u486=lambda n,t:(pos(n),re.sub(r'(\w+)#$',r'~{\1}',n),t)
key=lambda p:(p[0],int(p[1:]))
cpu=box('i486_PGA168','U',[
 ([u486(f'A{i}','output') for i in range(2,32)],[u486(n,'output') for n in ('BE0#','BE1#','BE2#','BE3#')]+[None]+[u486(n,'output') for n in ('ADS#','W/R#','D/C#','M/IO#','BLAST#','LOCK#','HLDA','FERR#')]+[None]+
  [u486(n,'output') for n in ('PLOCK#','BREQ','PCHK#','PWT','PCD','CACHE#','HITM#','SMIACT#','TDO')],15.24),
 ([u486(f'D{i}','bidirectional') for i in range(32)]+[None]+[u486(f'DP{i}','bidirectional') for i in range(4)],[u486(n,'input') for n in ('CLK','RESET','BRDY#','KEN#','EADS#','HOLD','INTR','NMI','A20M#')]+[None]+
  [u486(n,'input') for n in ('RDY#','BS8#','BS16#','BOFF#','AHOLD','FLUSH#','IGNNE#','UP#','SMI#','STPCLK#','SRESET','INV','WB/WT#','TCK','TDI','TMS')]+[None,u486('CLKMUL','input'),u486('VOLDET','passive')],15.24),
 ([(p,'VCC','power_in') for p in sorted((p for p,v in P486.items() if v=='VCC'),key=key)]+[None,(pos('VCC5'),'VCC5','passive')]+[(p,'NC','no_connect') for p in ('A13','C13')],
  [(p,'VSS','power_in') for p in sorted((p for p,v in P486.items() if v=='VSS'),key=key)],10.16)],'bridgeboard:PGA168_Socket')
# Raspberry Pi Pico 2 (Pico 2 data sheet, pinout) 
PICO={1:'GP0',2:'GP1',3:'GND',4:'GP2',5:'GP3',6:'GP4',7:'GP5',8:'GND',9:'GP6',10:'GP7',11:'GP8',12:'GP9',13:'GND',14:'GP10',15:'GP11',16:'GP12',17:'GP13',18:'GND',19:'GP14',20:'GP15',
 21:'GP16',22:'GP17',23:'GND',24:'GP18',25:'GP19',26:'GP20',27:'GP21',28:'GND',29:'GP22',30:'RUN',31:'GP26',32:'GP27',33:'AGND',34:'GP28',35:'ADC_VREF',36:'3V3_OUT',37:'3V3_EN',38:'GND',39:'VSYS',40:'VBUS'}
ptype=lambda n:'power_in' if n in('GND','AGND') else 'bidirectional' if n[:2]=='GP' else 'passive'
pico=box('Raspberry_Pi_Pico_2','U',[([(str(p),PICO[p],ptype(PICO[p])) for p in range(1,21)],[(str(p),PICO[p],ptype(PICO[p])) for p in range(40,20,-1)],12.7)],'bridgeboard:Raspberry_Pi_Pico_2')
def picofp():
    o=['(footprint "Raspberry_Pi_Pico_2" (version 20221018) (generator gen_full)','  (layer "F.Cu") (attr through_hole)','  (descr "Raspberry Pi Pico 2 on two 20-way headers or sockets, 17.78 mm apart; USB end at the top")',
       '  (fp_text reference "REF**" (at 0 -27.5) (layer "F.SilkS") (effects (font (size 1 1) (thickness 0.15))))','  (fp_text value "Raspberry_Pi_Pico_2" (at 0 27) (layer "F.Fab") (effects (font (size 1 1) (thickness 0.15))))']
    for lay,wd,x,y0,y1 in (('F.SilkS',0.15,10.5,-25.5,25.5),('F.CrtYd',0.05,10.75,-26.8,25.75)):
        P=[(-x,y0),(x,y0),(x,y1),(-x,y1),(-x,y0)]
        for a,b in zip(P,P[1:]): o.append(f'  (fp_line (start {a[0]} {a[1]}) (end {b[0]} {b[1]}) (stroke (width {wd}) (type solid)) (layer "{lay}"))')
    for p in range(1,41):
        x,y=(-8.89,-24.13+2.54*(p-1)) if p<=20 else (8.89,24.13-2.54*(p-21))
        o.append(f'  (pad "{p}" thru_hole {"rect" if p==1 else "circle"} (at {x} {y:.2f}) (size 1.7 1.7) (drill 1.0) (layers "*.Cu" "*.Mask"))')
    open(OUT+'bridgeboard.pretty/Raspberry_Pi_Pico_2.kicad_mod','w').write('\n'.join(o)+'\n)\n')
picofp()
# its socket: 17 x 17 on 2.54 mm, seen from the component side, so column A is on the right with row 1 at the top
def socket():
    o=['(footprint "PGA168_Socket" (version 20221018) (generator gen_full)','  (layer "F.Cu") (attr through_hole)','  (descr "168-pin 486 PGA socket, 17 x 17 x 2.54 mm, component side view; pin A1 at the bevelled corner")',
       '  (fp_text reference "REF**" (at 0 -24.5) (layer "F.SilkS") (effects (font (size 1 1) (thickness 0.15))))','  (fp_text value "PGA168_Socket" (at 0 24.5) (layer "F.Fab") (effects (font (size 1 1) (thickness 0.15))))']
    q=23.0
    for lay,wd in (('F.SilkS',0.15),('F.CrtYd',0.05)):
        e=q+(0 if lay=='F.SilkS' else 0.25); P=[(-e,-e),(e-3,-e),(e,-e+3),(e,e),(-e,e),(-e,-e)]
        for a,b in zip(P,P[1:]): o.append(f'  (fp_line (start {a[0]:.2f} {a[1]:.2f}) (end {b[0]:.2f} {b[1]:.2f}) (stroke (width {wd}) (type solid)) (layer "{lay}"))')
    for p in sorted(P486,key=key):
        x=(8-'ABCDEFGHJKLMNPQRS'.index(p[0]))*2.54; y=(int(p[1:])-9)*2.54
        o.append(f'  (pad "{p}" thru_hole {"rect" if p=="A1" else "circle"} (at {x:.2f} {y:.2f}) (size 1.55 1.55) (drill 0.9) (layers "*.Cu" "*.Mask"))')
    open(OUT+'bridgeboard.pretty/PGA168_Socket.kicad_mod','w').write('\n'.join(o)+'\n)\n')
socket()
# hole for a PC card bracket: 4 mm wide for a 3 mm screw, because published cards for the same bracket (Keystone 9202) differ by 0.9 mm; the outline is the bracket's tab
open(OUT+'bridgeboard.pretty/Bracket_Slot.kicad_mod','w').write('''(footprint "Bracket_Slot" (version 20221018) (generator gen_full)
  (layer "F.Cu") (attr through_hole)
  (descr "4 mm hole for an M3 or 4-40 screw with a washer, and the tab of an ISA bracket, which reaches to the left; grounds the bracket")
  (fp_text reference "REF**" (at 0 -5.4) (layer "F.SilkS") (effects (font (size 1 1) (thickness 0.15))))
  (fp_text value "Bracket_Slot" (at 0 5.4) (layer "F.Fab") (effects (font (size 1 1) (thickness 0.15))))
  (fp_rect (start -5 -4.1) (end 4.3 4.1) (stroke (width 0.05) (type solid)) (fill none) (layer "F.CrtYd"))
  (fp_rect (start -5 -4.1) (end 4.3 4.1) (stroke (width 0.05) (type solid)) (fill none) (layer "B.CrtYd"))
  (pad "1" thru_hole circle (at 0 0) (size 7 7) (drill 4) (layers "*.Cu" "*.Mask"))
)
''')
# ---------- SRAM. Pins read from the drawing in ISSI's data sheet (Dec 2015 and Jul 2016): 36 is VDD, 37 VSS ----------
SRP=dict(zip(range(1,49),'A4 A3 A2 A1 A0 NC CS# IO0 IO1 IO2 IO3 VDD VSS IO4 IO5 IO6 IO7 WE# NC A19 A18 A17 A16 A15 A14 A13 A12 A11 A10 A9 A20 IO8 IO9 IO10 IO11 VDD VSS IO12 IO13 IO14 IO15 LB# UB# OE# A8 A7 A6 A5'.split()))
sp=lambda n:[p for p,v in SRP.items() if v==n][0]
sram=box('IS61WV204816BLL','U',[([(str(sp(f'A{i}')),f'A{i}','input') for i in range(21)]+[None]+[(str(sp(n)),'~{%s}'%n[:-1],'input') for n in ('CS#','OE#','WE#','LB#','UB#')],
  [(str(sp(f'IO{i}')),f'IO{i}','bidirectional') for i in range(16)]+[None]+[(str(p),SRP[p],'power_in') for p in (12,36,13,37)]+[None]+[(str(p),'NC','no_connect') for p in (6,19)],12.7)],'Package_SO:TSOP-I-48_18.4x12mm_P0.5mm')
# ---------- MachXO2 in TQFP-144. Signal pins from Project Trellis (tools/xo2_tq144.json); supply pins as in Lattice's breakout board guide EB68, the same on an open board with the 4000 ----------
XT=json.load(open(HERE+'/xo2_tq144.json')); XV={36:'VCC',72:'VCC',108:'VCC',144:'VCC',118:'VCCIO0',123:'VCCIO0',135:'VCCIO0',79:'VCCIO1',88:'VCCIO1',102:'VCCIO1',37:'VCCIO2',51:'VCCIO2',66:'VCCIO2',30:'VCCIO3',16:'VCCIO4',7:'VCCIO5'}
XG=(8,18,29,46,53,64,80,90,101,116,124,134); assert set(XV)|set(XG)|{129}==set(range(1,145))-{int(k) for k in XT['4000']} and set(XT['1200'])<set(XT['4000'])
XJ={130:'TMS',131:'TCK',136:'TDI',137:'TDO'}
def xpin(p): f=XT['4000'][str(p)][2].replace('/',' '); return (str(p),f'{p}'+(' '+f if f else '')+('' if str(p) in XT['1200'] else ' (none on -1200)'),'bidirectional')
def xb(*b): return [xpin(p) for p in sorted(map(int,XT['4000'])) if XT['4000'][str(p)][0] in b and p not in XJ]
xo2=box('LCMXO2_TG144','U',[(xb(3,4,5),xb(1),17.78),(xb(2),xb(0),17.78),([(str(p),XV[p],'power_in') for p in sorted(XV)],[(str(p),'GND','power_in') for p in XG]+[None]+[(str(p),n,'output' if n=='TDO' else 'input') for p,n in XJ.items()]+[None,('129','NC','no_connect')],12.7)],'Package_QFP:TQFP-144_20x20mm_P0.5mm')
# 512K x 16 SRAM, TSOP-II-44: ISSI's data sheet for the IS61WV51216BLL, Rev. F
VRP=dict(zip(range(1,45),'A0 A1 A2 A3 A4 CE# IO0 IO1 IO2 IO3 VDD GND IO4 IO5 IO6 IO7 WE# A5 A6 A7 A8 A9 A10 A11 A12 A13 A14 A18 IO8 IO9 IO10 IO11 VDD GND IO12 IO13 IO14 IO15 LB# UB# OE# A15 A16 A17'.split()))
vp=lambda n:[p for p,v in VRP.items() if v==n][0]
vram=box('IS61WV51216BLL','U',[([(str(vp(f'A{i}')),f'A{i}','input') for i in range(19)]+[None]+[(str(vp(n)),'~{%s}'%n[:-1],'input') for n in ('CE#','OE#','WE#','LB#','UB#')],
  [(str(vp(f'IO{i}')),f'IO{i}','bidirectional') for i in range(16)]+[None]+[(str(p),VRP[p],'power_in') for p in (11,33,12,34)],12.7)],'Package_SO:TSOP-II-44_10.16x18.41mm_P0.8mm')
CUST={**CUST,'LCMXO2_TG144':xo2,'IS61WV51216BLL':vram,'i486_PGA168':cpu,'Raspberry_Pi_Pico_2':pico,'IS61WV204816BLL':sram,'74LVCH16245A':[Q('74LVCH16245A') if x=='74LVC16245A' else x for x in json.loads(json.dumps(buf))]}
CUST['74LVCH16245A']=box('74LVCH16245A','U',[(L,Rr,12.7),(gnds,[],7.62)],'Package_SO:TSSOP-48_6.1x12.5mm_P0.5mm')
# ---------- FPGA pins: a list of ports in perimeter order for each chip ----------
b8=[39,40,41,44,45,48,50,51,52]                                # shared with configuration: outputs only
ring=[p for p in list(range(110,145))+list(range(1,38))+list(range(67,109)) if p in IO and p!=93]
v=lambda n,a,b:[f'{n}[{i}]' for i in (range(a,b+1) if b>=a else range(a,b-1,-1))]
cpu_ports=v('ld',31,0)+['lbe_n[3]','lbe_n[2]','lbe_n[1]','lbe_n[0]','sr_oe_n','sr_we_n']+v('la',2,24)+['abuf_to_cpu','dbuf_oe_n','dbuf_to_cpu','cpu_a31','cpu_mio','cpu_dc','cpu_wr','cpu_ads_n','cpu_blast_n','cpu_lock_n','cpu_clk',
  'cpu_reset','cpu_brdy_n','cpu_ken_n','v_ok']+v('lk_in',0,5)+v('lk_out',3,5)
cpu_b8=['v_sel','cpu_eads_n','cpu_a20m_n','cpu_boff_n','cpu_intr','cpu_nmi','lk_out[0]','lk_out[1]','lk_out[2]']
br_ports=v('zx',15,0)+v('zc',0,5)+['zs','zbusy','zrst','int2_drive','rtc_sda']+v('lk_in',0,5)+v('isa_ad',15,0)+\
  ['isa_le_lo','isa_le_hi','isa_dbuf_oe_n','isa_dbuf_dir','isa_bale','isa_bclk','isa_ior_n','isa_iow_n','isa_memr_n','isa_memw_n','isa_iochrdy','isa_memcs16_n','isa_iocs16_n','isa_smemr_n','isa_smemw_n','isa_refresh_n','isa_resetdrv','isa_aen','isa_tc',
  'isa_dack[0]','isa_dack[1]','isa_dack[2]','sh_d']
br_b8=['speaker','sh_ld_n','sh_clk']+v('lk_out',0,5)
assert len(ring)==85 and len(cpu_ports)<=85 and len(br_ports)<=85,(len(ring),len(cpu_ports),len(br_ports))
def pinmap(pf,ports,b8p,flash):
    m={93:'clk50'}; m.update((a,b) for a,b in zip(ring,ports) if b); m.update(zip(b8,b8p)); m.update(flash); return m
CP=pinmap('C',cpu_ports,cpu_b8,{46:'fl_so',47:'fl_si',49:'fl_cs_n'})
for n_,p_ in (('sr_we_n',121),('cpu_clk',108)): q_=next(k for k,v_ in CP.items() if v_==n_); CP[q_],CP[p_]=CP.get(p_),n_     # full/build.sh places logic beside these two
CP={k:v_ for k,v_ in CP.items() if v_}
BP=pinmap('B',br_ports,br_b8,{})
# the board's wishes: tools/pins_full.py has exchanged pins of equal standing so that the wires cross less
OV=json.load(open(HERE+'/full_pins.json')) if os.path.exists(HERE+'/full_pins.json') else None; json.dump(sorted(IO),open(B+'/iopins.json','w'))
if OV:
    for new,old in ((OV['cpu'],CP),(OV['bridge'],BP)): assert sorted(new.values())==sorted(old.values()); old.clear(); old.update({int(p):q for p,q in new.items()})
# the two MachXO2: clocks on pins that lead to the clock network, the pins that say something while the chip starts up only as outputs or not at all
ZPORTS=['z_rst_n','z_as_n','z_uds_n','z_lds_n','z_read','z_doe','z_cfgin_n','z_ds1_n','z_ds0_n','z_berr_n','z_sense3']+v('z_fc',0,2)+v('z_al',1,7)+v('z_am',8,23)+v('z_d',0,15)+['z_slave_n','z_cfgout_n','z_dtack_n','z_cinh_n','z3_on','led','am_oe_n','am_out','d_oe_n','d_out','jp_z2_n','jp_io_n',
  'zs','busy','zrst']+v('zc',0,5)+v('zx',0,15)
VPORTS=['v_sel','h_wr','h_mio','v_ok']+v('la',2,19)+v('lbe_n',0,3)+v('ld',0,31)+v('s_d',0,15)+['s_we_n','s_oe_n','s_be_n[0]','s_be_n[1]']+v('s_a',0,15)+v('p_d',0,7)+['p_ctl','p_clk','p_lreq']
ZFIX={128:'clk50',92:'z_fcs_n'}; VFIX={128:'clk50',49:'hclk',109:'s_a[16]',110:'s_a[17]',120:'s_a[18]'}
zfree=[p for p in sorted(map(int,XT['1200'])) if p not in XJ and p not in ZFIX and p not in(109,110,119,120,40,44,45,70,71)]; vfree=[p for p in sorted(map(int,XT['4000'])) if p not in XJ and p not in VFIX and p!=119]
assert len(ZPORTS)<=len(zfree) and len(VPORTS)==len(vfree),(len(ZPORTS),len(zfree),len(VPORTS),len(vfree)); ZM={**ZFIX,**dict(zip(zfree,ZPORTS))}; VM={**VFIX,**dict(zip(vfree,VPORTS))}
if OV and 'zorro' in OV:
    for new,old in ((OV['zorro'],ZM),(OV['video'],VM)): assert sorted(new.values())==sorted(old.values()); old.clear(); old.update({int(p):q for p,q in new.items()})
def xn(t,q):                                                 # net name of a port of the Zorro (Z) or video (V) FPGA
    q=re.sub(r'\[(\d+)\]',r'\1',q)
    if q=='clk50': return 'CLK50_'+t
    if q=='hclk': return 'H_CLK'
    if t=='Z': return {'busy':'ZBUSY','led':'LED_CONFIGURED','jp_z2_n':'JP_Z2_n','jp_io_n':'JP_IO_n','z_sense3':'Z_SENSE3'}.get(q, q.upper().replace('_N','_n'))
    m=re.fullmatch(r'(s_be_n|lbe_n)(\d)',q)
    if m: return ('VR_BE' if m[1][0]=='s' else 'LBE')+m[2]+'_n'
    if q[:2]=='s_': return 'VR_'+q[2:].upper().replace('_N','_n')
    return {'h_wr':'CPU_WR','h_mio':'CPU_MIO','p_ctl':'V_CTL','p_clk':'V_STB','p_lreq':'V_LREQ'}.get(q,re.sub(r'^P_D','V_D',q.upper()))
def xnets(t,m): f={str(p):'+3V3' for p in XV}; f.update({str(p):'GND' for p in XG}); f['129']=None; f.update({str(p):None for p in map(int,XT['4000']) if p not in XJ}); f.update({str(p):xn(t,q) for p,q in m.items()}); f['119']='X_PROGRAMN_'+t; return f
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
BUCK='Package_TO_SOT_SMD:SOT-23-6_Handsoldering'      # the 6-pin case sheds heat far better than the 5-pin one: 106 against 188 degrees a watt (TI)
def Rz(v,sheet,x,y,a,b): rc[0]+=1; add(f'R{rc[0]}','Device','R',v,RF,sheet,[(1,x*g,y*g)],{1:a,2:b})
def Cz(v,sheet,x,y,a,b='GND',fp=CF): cc[0]+=1; add(f'C{cc[0]}','Device','C',v,fp,sheet,[(1,x*g,y*g)],{1:a,2:b})
def B245(ref,val,sheet,x,y,nets): add(ref,'bridgeboard',val,val,FB,sheet,[(1,x*g,y*g),(2,(x+21)*g,(y+3)*g)],nets)
LD='LED_SMD:LED_0805_2012Metric_Pad1.15x1.40mm_HandSolder'
# -- FPGAs --
FP='Package_QFP:TQFP-144_20x20mm_P0.5mm'
add('U1','bridgeboard','LFE5U-45F-TG144','LFE5U-45F-6TG144C',FP,'fpga1',[(1,22*g,16*g),(2,78*g,16*g),(3,108*g,16*g),(5,140*g,18*g)],fpganets('C',CP)); parts[-1]['more']=[('config',4,34*g,14*g)]
add('U2','bridgeboard','LFE5U-45F-TG144','LFE5U-45F-6TG144C',FP,'fpga2',[(1,22*g,16*g),(2,78*g,16*g),(3,108*g,16*g),(5,140*g,18*g)],fpganets('B',BP)); parts[-1]['more']=[('config',4,34*g,60*g)]
add('X1','Oscillator','ASV-xxxMHz','50 MHz 3.3V','Oscillator:Oscillator_SMD_Abracon_ASV-4Pin_7.0x5.1mm_HandSoldering','fpga1',[(1,30*g,72*g)],{1:'OSC_EN',2:'GND',3:'CLK50_R',4:'+3V3'})
Rz('10k','fpga1',18,71,'+3V3','OSC_EN'); Rz('33','fpga1',44,72,'CK_C','CLK50_C'); Rz('33','fpga1',52,72,'CK_B','CLK50_B'); Cz('100n','fpga1',60,72,'+3V3')
def Lz(ref,v,sh,x,y,a): add(ref,'Device','LED',v,LD,sh,[(1,x*g,y*g)],{1:'GND',2:a})
Rz('1k','fpga1',78,70,'+3V3','LED1_A'); add('D1','Device','LED','486 running',LD,'fpga1',[(1,82*g,80*g)],{1:'CPU_RESET',2:'LED1_A'}); Rz('1k','fpga1',96,70,'+3V3','LED2_A'); Lz('D2','3V3 power','fpga1',100,80,'LED2_A')
Rz('1k','fpga2',30,72,'LED_CONFIGURED','LED3_A'); Lz('D3','Amiga has configured the card','fpga2',34,82,'LED3_A')
Rz('100','fpga1',118,72,'SPEAKER','SPK'); add('J7','Connector_Generic','Conn_01x02','Piezo speaker','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical','fpga1',[(1,132*g,74*g)],{1:'SPK',2:'GND'})
# speed jumpers
add('JP1','Connector_Generic','Conn_02x02_Odd_Even','Bus speed: A = 1-2, B = 3-4','Connector_PinHeader_2.54mm:PinHeader_2x02_P2.54mm_Vertical','fpga2',[(1,76*g,74*g)],{1:'JP0_n',2:'GND',3:'JP1_n',4:'GND'})
Rz('10k','fpga2',50,72,'+3V3','JP0_n'); Rz('10k','fpga2',56,72,'+3V3','JP1_n')
add('JP2','Connector_Generic','Conn_01x02','Fit for Amiga I/O space','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical','fpga2',[(1,112*g,74*g)],{1:'JP_IO_n',2:'GND'}); Rz('10k','fpga2',98,72,'+3V3','JP_IO_n')
# -- configuration, once per FPGA --
for pf,y,u,j,s in (('C',14,'U3','J5','SW1'),('B',60,'U4','J6','SW2')):
    add(u,'Memory_Flash','W25Q128JVS','W25Q128JVS','Package_SO:SOIC-8_5.23x5.23mm_P1.27mm','config',[(1,92*g,(y+8)*g)],{1:pf+'_FCS_n',2:pf+'_MISO',3:pf+'_WP_n',4:'GND',5:pf+'_MOSI',6:pf+'_SCK',7:pf+'_HOLD_n',8:'+3V3'})
    Cz('100n','config',108,y+8,'+3V3')
    for i,(vv,a,b) in enumerate([('1k','+3V3',pf+'_CCLK'),('4.7k','+3V3',pf+'_PROGRAMN'),('4.7k','+3V3',pf+'_INITN'),('4.7k','+3V3',pf+'_DONE'),('4.7k','+3V3',pf+'_CFG1'),('4.7k','+3V3',pf+'_FCS_n'),('10k','+3V3',pf+'_WP_n'),('10k','+3V3',pf+'_HOLD_n'),
            ('4.7k','+3V3',pf+'_TMS'),('4.7k','+3V3',pf+'_TDI'),('4.7k',pf+'_TCK','GND'),('33',pf+'_CCLK',pf+'_SCK')]): Rz(vv,'config',16+i*8,y+36,a,b)
    add(j,'Connector_Generic','Conn_01x06','JTAG '+('CPU FPGA' if pf=='C' else 'bridge FPGA'),'Connector_PinHeader_2.54mm:PinHeader_1x06_P2.54mm_Vertical','config',[(1,136*g,(y+8)*g)],{1:'+3V3',2:'GND',3:pf+'_TCK',4:pf+'_TDI',5:pf+'_TDO',6:pf+'_TMS'})
    add(s,'Switch','SW_Push','Reload '+('CPU FPGA' if pf=='C' else 'bridge FPGA'),'Button_Switch_SMD:SW_SPST_B3S-1000','config',[(1,136*g,(y+24)*g)],{1:pf+'_PROGRAMN',2:'GND'})
# -- 486 --
n486={}
for p,x in P486.items():
    if x in('VCC','VCC5'): n486[p]='VCPU'
    elif x=='VSS': n486[p]='GND'
    elif x in('NC','HLDA','PLOCK#','BREQ','PCHK#','PWT','PCD','CACHE#','HITM#','SMIACT#','TDO'): n486[p]=None
    elif re.fullmatch(r'(A|D|DP)\d+',x): n486[p]='P_'+x
    else: n486[p]={'BRDY#':'CPU_BRDY_n','KEN#':'CPU_KEN_n','EADS#':'CPU_EADS_n','A20M#':'CPU_A20M_n','RESET':'CPU_RESET','BOFF#':'CPU_BOFF_n','INTR':'CPU_INTR','NMI':'CPU_NMI','VOLDET':'VOLDET'}.get(x,'P_'+x.replace('/','').replace('#','_n'))
add('U5','bridgeboard','i486_PGA168','486 in 168-pin PGA socket','bridgeboard:PGA168_Socket','cpu',[(1,30*g,14*g),(2,80*g,14*g),(3,126*g,14*g)],n486)
# control outputs of the 486, always buffered; A31 tells the reset vector from low memory
add('U6','74xx','74LS245','74LVC245A','Package_SO:SOIC-20W_7.5x12.8mm_P1.27mm','cpu',[(1,34*g,62*g)],{1:'GND',19:'GND',10:'GND',20:'+3V3',2:'CPU_ADS_n',18:'P_ADS_n',3:'CPU_WR',17:'P_WR_n',4:'CPU_DC',16:'P_DC_n',5:'CPU_MIO',15:'P_MIO_n',
    6:'CPU_LOCK_n',14:'P_LOCK_n',7:'CPU_A31',13:'P_A31',8:'CPU_BLAST_n',12:'P_BLAST_n',9:None,11:'U6_SPARE'})
Rz('33','cpu',60,62,'CPU_CLK','P_CLK'); Rz('10k','cpu',68,62,'U6_SPARE','GND'); Rz('10k','cpu',76,62,'P_LOCK_n','GND')
def Nc(ref,vv,sh,x,y,com,p): add(ref,'Device','R_Network08',vv,'Resistor_THT:R_Array_SIP9',sh,[(1,x*g,y*g)],{1:com,**{i+2:n for i,n in enumerate(p)}})
Nc('RN7','10k','cpu',92,62,'VCPU',['P_RDY_n','P_BS8_n','P_BS16_n',None,'P_FLUSH_n','P_IGNNE_n','P_UP_n','P_SMI_n']); Nc('RN8','10k','cpu',116,62,'VCPU',['P_STPCLK_n','P_INV','P_TCK','P_TDI','P_TMS','P_ADS_n','P_WR_n','P_DC_n'])
Nc('RN9','10k','cpu',140,62,'VCPU',['P_MIO_n','P_BLAST_n','P_FERR_n','P_DP0','P_DP1','P_DP2','P_DP3','P_CLKMUL'])
for i,(vv,a,b) in enumerate((('4.7k','P_A30','GND'),('4.7k','P_A31','GND'),('1k','P_AHOLD','GND'),('1k','P_SRESET','GND'),('1k','P_WBWT_n','GND'),('1k','P_HOLD','GND'),
    ('4.7k','+3V3','CPU_RESET'),('4.7k','+3V3','CPU_BRDY_n'),('4.7k','+3V3','CPU_EADS_n'),('4.7k','+3V3','CPU_A20M_n'),('4.7k','CPU_KEN_n','GND'),('4.7k','+3V3','CPU_BOFF_n'),('4.7k','CPU_INTR','GND'),('4.7k','CPU_NMI','GND'),('4.7k','CPU_CLK','GND'))): Rz(vv,'cpu',16+i*9,88,a,b)
Cz('100n','cpu',104,102,'+3V3')
# -- HDMI: the video FPGA sends the picture over eleven wires; the Pico's HSTX pins drive the pairs through 270 ohms, as on Raspberry Pi's own DVI board --
npi={p:('GND' if x in('GND','AGND') else None) for p,x in PICO.items()}
npi.update({1:'V_D0',2:'V_D1',4:'V_D2',5:'V_D3',6:'V_D4',7:'V_D5',9:'V_D6',10:'V_D7',11:'PI_STB',12:'PI_CTL',14:'PI_LREQ',39:'PI_VSYS'})
TM=[(16,1,'D2P'),(17,3,'D2N'),(19,4,'D1P'),(20,6,'D1N'),(21,7,'D0P'),(22,9,'D0N'),(24,10,'CKP'),(25,12,'CKN')]   # Pico pin, HDMI pin
nh={p:'GND' for p in (2,5,8,11,17,'SH')}; nh.update({13:None,14:None,15:None,16:None,18:'HDMI_5V',19:None})
for i,(p,h,nm) in enumerate(TM): npi[p]='PI_'+nm; nh[h]='TM_'+nm; Rz('270','hdmi',74+i*8,24,'PI_'+nm,'TM_'+nm)
add('U39','bridgeboard','Raspberry_Pi_Pico_2','Raspberry Pi Pico 2','bridgeboard:Raspberry_Pi_Pico_2','hdmi',[(1,40*g,18*g)],npi)
add('J8','Connector','HDMI_A','10029449-111RLF','Connector_HDMI:HDMI_A_Amphenol_10029449-x01xLF_Horizontal','hdmi',[(1,100*g,56*g)],nh)
add('F1','Device','Polyfuse','0.2A PTC','Fuse:Fuse_1206_3216Metric_Pad1.42x1.75mm_HandSolder','hdmi',[(1,78*g,48*g)],{1:'+5V',2:'HDMI_5V'}); Cz('100n','hdmi',86,48,'HDMI_5V')
for i,(a,b) in enumerate((('V_STB','PI_STB'),('V_CTL','PI_CTL'),('PI_LREQ','V_LREQ'))): Rz('33','hdmi',16+i*8,58,a,b)
add('D5','Device','D_Schottky','SS14','Diode_SMD:D_SMA_Handsoldering','hdmi',[(1,50*g,62*g)],{1:'PI_VSYS',2:'+5V'}); Cz('10u 10V','hdmi',60,62,'PI_VSYS'); Cz('100n','hdmi',66,62,'PI_VSYS')
add('JP5','Connector_Generic','Conn_01x02','Fit to turn HDMI off','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical','hdmi',[(1,134*g,70*g)],{1:'JP_VGA_n',2:'GND'}); Rz('10k','hdmi',124,68,'+3V3','JP_VGA_n')
for i in (1,2): add(f'H{i}','Mechanical','MountingHole_Pad','Card bracket, Keystone 9202','bridgeboard:Bracket_Slot','hdmi',[(1,(128+i*8)*g,24*g)],{1:'GND'})
# -- 486 supply: 3.45 V from a buck, or 5 V through Q3. 5 V needs JP3 fitted AND the VOLDET pin open; 3 V chips ground it --
add('U38','Regulator_Switching','TLV62569DDC','TLV62569PDDC',BUCK,'cpupwr',[(1,30*g,24*g)],{1:'CPU5_n',2:'GND',3:'SWC',4:'+5V',5:None,6:'FBC'}); add('L3','Device','L','2.2u Isat 3A+','Inductor_SMD:L_Bourns-SRN4018','cpupwr',[(1,42*g,23*g)],{1:'SWC',2:'VCPU'})
Rz('100k 1%','cpupwr',50,22,'VCPU','FBC'); Rz('21.0k 1%','cpupwr',50,37,'FBC','GND'); Cz('10u 10V','cpupwr',18,26,'+5V'); Cz('10u 10V','cpupwr',60,26,'VCPU'); Cz('10u 10V','cpupwr',66,26,'VCPU'); Cz('10u 10V','cpupwr',72,26,'VCPU')
add('Q3','Transistor_FET','AO3401A','AO3401A','Package_TO_SOT_SMD:SOT-23','cpupwr',[(1,100*g,26*g)],{1:'CPU5_n',2:'+5V',3:'VCPU'})
add('Q2','Transistor_FET','BSS138','BSS138','Package_TO_SOT_SMD:SOT-23','cpupwr',[(1,100*g,48*g)],{1:'VOLDET',2:'JP3_A',3:'CPU5_n'})
Rz('10k','cpupwr',84,46,'+5V','VOLDET'); Rz('10k','cpupwr',114,46,'+5V','CPU5_n')
add('JP3','Connector_Generic','Conn_01x02','Fit for a 5 V 486','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical','cpupwr',[(1,124*g,50*g)],{1:'JP3_A',2:'GND'})
add('JP4','Connector_Generic','Conn_01x02','CLKMUL low: x2','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical','cpupwr',[(1,60*g,60*g)],{1:'JP4_A',2:'GND'}); Rz('470','cpupwr',48,56,'P_CLKMUL','JP4_A')
for i in range(22): Cz('100n','cpupwr',16+(i%11)*8,78+14*(i//11),'VCPU')
Rz('1k','cpupwr',134,22,'CPU5_n','LED4_K'); add('D4','Device','LED','486 at 5 V',LD,'cpupwr',[(1,138*g,34*g)],{1:'LED4_K',2:'+5V'})
# -- 486 bus buffers. U8 and U9 turn round while the card has the bus, for invalidation; A25-A29 then read 0 --
ab=[(f'LA{i}',f'P_A{i}') for i in range(2,25)]+[(f'LBE{i}_n',f'P_BE{i}_n') for i in range(4)]
B245('U8','74LVCH16245A','membuf',30,14,bufnets(ab[:16],'ABUF_TO_CPU','CPU_RESET')); B245('U9','74LVCH16245A','membuf',30,46,bufnets(ab[16:]+[(f'LA{i}',f'P_A{i}') for i in range(25,30)],'ABUF_TO_CPU','CPU_RESET'))
B245('U10','74LVCH16245A','membuf',90,14,bufnets([(f'LD{i}',f'P_D{i}') for i in range(16)],'DBUF_TO_CPU','DBUF_OE_n')); B245('U11','74LVCH16245A','membuf',90,46,bufnets([(f'LD{i}',f'P_D{i}') for i in range(16,32)],'DBUF_TO_CPU','DBUF_OE_n'))
for i,(vv,a,b) in enumerate((('4.7k','ABUF_TO_CPU','GND'),('4.7k','+3V3','DBUF_OE_n'),('4.7k','DBUF_TO_CPU','GND'),*(('1k',f'LA{i}','GND') for i in range(25,30)))): Rz(vv,'membuf',16+i*8,84,a,b)
for i in range(16): Cz('100n','membuf',16+i*6,100,'+3V3')
# -- SRAM --
for k,(ref,x,y,hi,bk) in enumerate((('U12',22,14,0,0),('U13',58,14,1,0),('U14',94,14,0,1),('U15',130,14,1,1),('U34',22,54,0,2),('U35',58,54,1,2),('U36',94,54,0,3),('U37',130,54,1,3))):
    n={}
    for p,s in SRP.items():
        if s=='VDD': n[p]='+3V3'
        elif s=='VSS': n[p]='GND'
        elif s=='NC': n[p]=None
        elif s[0]=='A': i=int(s[1:]); n[p]=f'LA{i+2}'
        elif s[:2]=='IO': n[p]=f'LD{int(s[2:])+16*hi}'
        else: n[p]={'CS#':f'SR_CE{bk}_n','OE#':'SR_OE_n','WE#':'SR_WE_n','LB#':f'LBE{2*hi}_n','UB#':f'LBE{2*hi+1}_n'}[s]
    add(ref,'bridgeboard','IS61WV204816BLL','IS61WV204816BLL-10TLI'+('' if bk==0 else f' (for {8*bk+8} MB)'),'Package_SO:TSOP-I-48_18.4x12mm_P0.5mm','sram',[(1,x*g,y*g)],n)
add('U33','74xx','74LS139','74LVC139A','Package_SO:SOIC-16_3.9x9.9mm_P1.27mm','sram',[(1,28*g,94*g),(2,56*g,94*g),(3,76*g,94*g)],{1:'GND',2:'LA23',3:'LA24',4:'SR_CE0_n',5:'SR_CE1_n',6:'SR_CE2_n',7:'SR_CE3_n',8:'GND',
    15:'GND',14:'GND',13:'GND',12:None,11:None,10:None,9:None,16:'+3V3'})
for i,s in enumerate(('SR_OE_n','SR_WE_n')): Rz('4.7k','sram',88+i*8,92,'+3V3',s)
for i in range(17): Cz('100n','sram',14+i*5.4,108,'+3V3')
# -- Zorro --
add('J1','bridgeboard','Zorro_II_Edge','Zorro II 100-pin edge','bridgeboard:Zorro_II_CardEdge','zorro',[(1,33*g,16*g)],{})
# What the slot's pins are called, Zorro II names; Zorro III uses some for other things (full/ZORRO3.md)
ZC=['RST_n','AS_n','UDS_n','LDS_n','READ','DOE','CFGIN_n']; Z3={17:'CINH_n',31:'FC0',33:'FC1',35:'FC2',46:'BERR_n',51:'DS0_n',66:'DTACK_n',91:'SENSE3',97:'FCS_n',98:'DS1_n'}; zn={}
for p in ZP:
    n=ZP[p]; c=clean(n); zn[p]='ZS_'+Z3[p] if p in Z3 else 'GND' if n=='GND' else '+5V' if n=='+5V' else 'ZS_'+c if (c in ZC or c in('SLAVE_n','CFGOUT_n','INT2_n') or re.fullmatch(r'A([1-9]|1\d|2[0-3])|D\d+',c)) else None
parts[-1]['nets']={str(p):vv for p,vv in zn.items()}
B245('U16','74LVC16245A','zorro',75,14,bufnets([(f'Z_AL{i}',f'ZS_A{i}') for i in range(1,8)]+[('Z_'+n,'ZS_'+n) for n in ZC+['FCS_n','DS1_n']],'GND','GND'))
B245('U17','74LVC16245A','zorro',75,42,bufnets([(f'Z_AM{i}',f'ZS_A{i}') for i in range(8,24)],'AM_OUT','AM_BUF_n'))
B245('U18','74LVC16245A','zorro',75,70,bufnets([(f'Z_D{i}',f'ZS_D{i}') for i in range(16)],'D_OUT','D_BUF_n'))
add('U19','74xx','74LS125','74LVC125A','Package_SO:SOIC-14_3.9x8.7mm_P1.27mm','zorro',[(1,120*g,18*g),(2,120*g,29*g),(3,120*g,40*g),(4,120*g,51*g),(5,138*g,18*g)],
    {1:'+3V3',2:'GND',3:None,4:'GND',5:'Z_CFGOUT_n',6:'ZS_CFGOUT_n',10:'DTACK_G_n',9:'GND',8:'ZS_DTACK_n',13:'CINH_G_n',12:'GND',11:'ZS_CINH_n',14:'+3V3',7:'GND'})
add('Q1','Transistor_FET','BSS138','BSS138','Package_TO_SOT_SMD:SOT-23','zorro',[(1,120*g,64*g)],{1:'INT2_DRIVE',2:'GND',3:'ZS_INT2_n'})
for i,(a,b) in enumerate((('+3V3','Z_SLAVE_n'),('+3V3','Z_CFGOUT_n'),('+3V3','D_OE_n'),('+3V3','AM_OE_n'),('D_OUT','GND'),('INT2_DRIVE','GND'))): Rz('2.2k' if i<4 else '4.7k','zorro',110+i*7,82,a,b)      # 2.2k: a MachXO2 that is blank or waking up pulls its pins down with up to 305 uA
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
line=lambda i:{0:I('IOCHCK_n'),1:'JP0_n',2:'JP1_n',13:'P_FERR_n'}.get(i, I(f'IRQ{i}') if i in(3,4,5,6,7,9,10,11,12,14,15) else 'GND'); drq=lambda i:'JP_VGA_n' if i==4 else I(f'DRQ{i}')
for ref,x,f,ds,q7 in (('U26',24,[drq(i) for i in range(8)],'SH_IRQ_HI','SH_D'),('U27',50,[line(i) for i in range(8,16)],'SH_IRQ_LO','SH_IRQ_HI'),('U28',76,[line(i) for i in range(8)],'GND','SH_IRQ_LO')):
    add(ref,'74xx','74HC165','74LVC165A','Package_SO:SOIC-16_3.9x9.9mm_P1.27mm','isa2',[(1,x*g,24*g)],{1:'SH_LD_n',2:'SH_CLK',15:'GND',10:ds,11:f[0],12:f[1],13:f[2],14:f[3],3:f[4],4:f[5],5:f[6],6:f[7],9:q7,7:None,8:'GND',16:'+3V3'})
add('X2','Oscillator','ASV-xxxMHz','14.31818 MHz 3.3V','Oscillator:Oscillator_SMD_Abracon_ASV-4Pin_7.0x5.1mm_HandSoldering','isa2',[(1,104*g,24*g)],{1:'+3V3',2:'GND',3:'OSC14',4:'+3V3'})
def Nz(ref,vv,x,y,com,p): add(ref,'Device','R_Network08',vv,'Resistor_THT:R_Array_SIP9','isa2',[(1,x*g,y*g)],{1:com,**{i+2:n for i,n in enumerate(p)}})
Nz('RN1','10k',24,54,'+5V',[I(f'D{i}') for i in range(8)]); Nz('RN2','10k',46,54,'+5V',[I(f'D{i}') for i in range(8,16)]); Nz('RN3','10k',68,54,'+5V',[I(f'IRQ{i}') for i in (3,4,5,6,7,9,10,11)])
Nz('RN4','10k',90,54,'+5V',[I('IRQ12'),I('IRQ14'),I('IRQ15'),I('IOCHCK_n'),I('MASTER_n'),I('MEMCS16_n'),I('IOCS16_n'),None])
Nz('RN5','4.7k',112,54,'+3V3',['ISA_IOR_n','ISA_IOW_n','ISA_MEMR_n','ISA_MEMW_n','ISA_SMEMR_n','ISA_SMEMW_n','ISA_REFRESH_n','ISA_RESETDRV']); Nz('RN6','10k',134,54,'GND',[I(f'DRQ{i}') for i in (0,1,2,3,5,6,7)]+[None])
for i,(vv,a,b) in enumerate((('4.7k','+3V3','ISA_DBUF_OE_n'),('4.7k','ISA_LE_LO','GND'),('4.7k','ISA_LE_HI','GND'),('4.7k','ISA_BALE','GND'),('4.7k','ISA_AEN','GND'),('4.7k','ISA_TC','GND'),('4.7k','+3V3','ISA_DACK2'),('4.7k','ISA_DACK0','GND'),('4.7k','ISA_DACK1','GND'),
    ('1k','+5V',I('IOCHRDY')),('10k','U24_SPARE','GND'),('10k','U23_SPARE','GND'))): Rz(vv,'isa2',16+i*8,80,a,b)
for i in range(21): Cz('100n','isa2',14+i*6-(66 if i>10 else 0),92+(10 if i>10 else 0),'+3V3')
Cz('100n','isa2',92,92,'+5V'); Cz('100n','isa2',98,92,'+5V'); Cz('47u 10V','isa2',104,92,'+5V',fp=CB)
# -- clock chip --
add('U29','Timer_RTC','MCP7940N-xSN','MCP7940N-I/SN','Package_SO:SOIC-8_3.9x4.9mm_P1.27mm','power',[(1,108*g,48*g)],{1:'RTC_X1',2:'RTC_X2',3:'VBAT',4:'GND',5:'RTC_SDA',6:'SPEAKER',7:None,8:'+3V3'})
add('Y1','Device','Crystal','32.768 kHz, 6-9 pF','Crystal:Crystal_DS26_D2.0mm_L6.0mm_Horizontal','power',[(1,92*g,52*g)],{1:'RTC_X1',2:'RTC_X2'}); Cz('10p C0G','power',86,58,'RTC_X1'); Cz('10p C0G','power',98,58,'RTC_X2')
add('BT1','Device','Battery_Cell','CR2032','Battery:BatteryHolder_Keystone_3002_1x2032','power',[(1,132*g,50*g)],{1:'BAT',2:'GND'}); Rz('1k','power',124,46,'BAT','VBAT'); Cz('100n','power',122,56,'VBAT'); Cz('100n','power',128,56,'+3V3')
Rz('4.7k','power',144,46,'+3V3','RTC_SDA')
# -- power --
SOT='Package_TO_SOT_SMD:SOT-23-5_HandSoldering'
for ref,x,en,out,ind,r2,sw,fb in (('U30',24,'+5V','+3V3','L1','22.1k 1%','SW33','FB33'),('U31',76,'+3V3','+1V1','L2','120k 1%','SW11','FB11')):
    add(ref,'Regulator_Switching','TLV62569DDC','TLV62569PDDC',BUCK,'power',[(1,x*g,20*g)],{1:en,2:'GND',3:sw,4:'+5V',5:None,6:fb}); add(ind,'Device','L','2.2u Isat 3A+','Inductor_SMD:L_Bourns-SRN4018','power',[(1,(x+12)*g,19*g)],{1:sw,2:out})
    Rz('100k 1%','power',x+18,18,out,fb); Rz(r2,'power',x+18,33,fb,'GND'); Cz('10u 10V','power',x-9,22,'+5V'); Cz('22u 6.3V' if out=='+3V3' else '10u','power',x+24,22,out)
add('U32','Regulator_Linear','AP2112K-2.5','AP2112K-2.5',SOT,'power',[(1,24*g,46*g)],{1:'+3V3',2:'GND',3:'+3V3',4:None,5:'+2V5'}); Cz('1u','power',13,48,'+3V3'); Cz('10u','power',36,48,'+2V5')
add('FB1','Device','FerriteBead_Small','120R @100MHz','Inductor_SMD:L_0805_2012Metric_Pad1.05x1.20mm_HandSolder','power',[(1,44*g,46*g)],{1:'+2V5',2:'VCCAUX'}); Cz('10u','power',52,48,'VCCAUX')
for k,y in ((0,74),(1,90)):
    for i in range(8): Cz('100n','power',14+i*5,y,'+1V1')
    Cz('10u','power',54,y,'+1V1')
    for i in range(4): Cz('100n','power',62+i*5,y,'VCCAUX')
    for i in range(9): Cz('100n','power',84+i*5,y,'+3V3')
    for i in range(2): Cz('1u','power',130+i*5,y,'+3V3')
# -- the Zorro FPGA: inputs through U16 and U44, addresses and data through U17 and U18. U45-U49, (A and B) or C, let go of the bus as soon as /FCS rises --
XP='Package_QFP:TQFP-144_20x20mm_P0.5mm'
zxn=xnets('Z',ZM); zxn.update({'130':'X_TMS','131':'X_TCK','136':'X_TDI','137':'X_CHAIN'}); add('U40','bridgeboard','LCMXO2_TG144','LCMXO2-1200HC-6TG144C',XP,'zorro2',[(1,30*g,14*g),(2,82*g,14*g),(3,126*g,14*g)],zxn)
add('U44','74xx','74LS245','74LVC245A','Package_SO:SOIC-20W_7.5x12.8mm_P1.27mm','zorro2',[(1,26*g,56*g)],{1:'GND',19:'GND',10:'GND',20:'+3V3',2:'Z_DS0_n',18:'ZS_DS0_n',3:'Z_BERR_n',17:'ZS_BERR_n',4:'Z_FC0',16:'ZS_FC0',5:'Z_FC1',15:'ZS_FC1',6:'Z_FC2',14:'ZS_FC2',7:'Z_SENSE3',13:'ZS_SENSE3',8:None,12:'Z_SPARE',9:None,11:'Z_SPARE'})
for i,(u,a_,b_,c_,y_) in enumerate((('U45','ZS_FCS_n','AM_OUT','AM_OE_n','AM_BUF_n'),('U46','ZS_FCS_n','AM_OUT','D_OE_n','D_BUF_n'),('U47','Z_FCS_n','Z3_ON','Z_SLAVE_n','ZS_SLAVE_n'),('U48','Z_FCS_n','+3V3','Z_DTACK_n','DTACK_G_n'),('U49','Z_FCS_n','+3V3','Z_CINH_n','CINH_G_n'))):
    add(u,'74xGxx','74LVC1G0832','SN74LVC1G0832DBV','Package_TO_SOT_SMD:SOT-23-6_Handsoldering','zorro2',[(1,(54+i*21)*g,(56+i%2*8)*g)],{1:a_,2:'GND',3:b_,4:y_,5:'+3V3',6:c_})
add('JP6','Connector_Generic','Conn_01x02','Fit to be a Zorro II card in any slot','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical','zorro2',[(1,140*g,74*g)],{1:'JP_Z2_n',2:'GND'}); Rz('10k','zorro2',152,74,'+3V3','JP_Z2_n')
for i,(vv,a,b) in enumerate((('2.2k','+3V3','Z_DTACK_n'),('2.2k','+3V3','Z_CINH_n'),('4.7k','AM_OUT','GND'),('4.7k','Z3_ON','GND'),('10k','+3V3','ZS_SENSE3'),('2.2k','ZRST','+3V3'),('4.7k','ZS','GND'),('4.7k','ZBUSY','GND'),('4.7k','+3V3','X_PROGRAMN_Z'))): Rz(vv,'zorro2',46+i*9,76,a,b)
for i in range(16): Cz('100n','zorro2',14+i*5.8,98,'+3V3')
Cz('10u','zorro2',108,98,'+3V3')
# -- the video FPGA and its memory --
vxn=xnets('V',VM); vxn.update({'130':'X_TMS','131':'X_TCK','136':'X_CHAIN','137':'X_TDO'}); add('U41','bridgeboard','LCMXO2_TG144','LCMXO2-4000HC-6TG144C',XP,'video',[(1,30*g,14*g),(2,82*g,14*g),(3,126*g,14*g)],vxn)
vn={}
for p,x in VRP.items(): vn[p]='+3V3' if x=='VDD' else 'GND' if x in('GND','CE#') else {'OE#':'VR_OE_n','WE#':'VR_WE_n','LB#':'VR_BE0_n','UB#':'VR_BE1_n'}.get(x) or ('VR_A'+x[1:] if x[0]=='A' else 'VR_D'+x[2:])
add('U42','bridgeboard','IS61WV51216BLL','IS61WV51216BLL-10TLI','Package_SO:TSOP-II-44_10.16x18.41mm_P0.8mm','video',[(1,26*g,58*g)],vn)
add('U43','74xx','74LS125','74LVC125A','Package_SO:SOIC-14_3.9x8.7mm_P1.27mm','video',[(1,60*g,54*g),(2,60*g,65*g),(3,82*g,54*g),(4,82*g,65*g),(5,100*g,56*g)],{1:'GND',2:'CLK50_R',3:'CK_C',4:'GND',5:'CLK50_R',6:'CK_B',10:'GND',9:'CLK50_R',8:'CK_Z',13:'GND',12:'CLK50_R',11:'CK_V',14:'+3V3',7:'GND'})
for i,(vv,a,b) in enumerate((('33','CK_Z','CLK50_Z'),('33','CK_V','CLK50_V'),('33','CPU_CLK','H_CLK'),('4.7k','+3V3','VR_OE_n'),('4.7k','+3V3','VR_WE_n'),('4.7k','V_OK','GND'),('4.7k','V_SEL','GND'),('4.7k','+3V3','X_PROGRAMN_V'),('4.7k','X_TCK','GND'),('4.7k','+3V3','X_TMS'),('4.7k','+3V3','X_TDI'))): Rz(vv,'video',56+i*9,82,a,b)
add('J9','Connector_Generic','Conn_01x06','JTAG Zorro and video FPGA','Connector_PinHeader_2.54mm:PinHeader_1x06_P2.54mm_Vertical','video',[(1,134*g,56*g)],{1:'+3V3',2:'GND',3:'X_TCK',4:'X_TDI',5:'X_TDO',6:'X_TMS'})
for i in range(15): Cz('100n','video',14+i*5.8,103,'+3V3')
Cz('10u','video',103,103,'+3V3')
for i,(n,x,y) in enumerate([('+5V',112,16),('GND',119,16),('+3V3',126,16),('+1V1',133,16),('VCCAUX',140,16),('VBAT',147,16),('VCPU',154,16),('HDMI_5V',154,26)]): add(f'#FLG{i+1:02d}','power','PWR_FLAG','PWR_FLAG','','power',[(1,x*g,y*g)],{1:n})
for i,q in enumerate(('ZS_FCS_n','ZS_DS1_n')): Rz('10k','zorro2',127+i*36,74+i*0,'+3V3',q)      # a Zorro II slot leaves these two pins open
# -- where fast lines cross from one supply area to another, and under the contacts: the return current changes over here (tools/si/cavity.py) --
JOIN=[('+5V',x,y) for x,y in((204.5,70),(203,77),(213,78),(216,84),(205,87),(203,93),(218,97),(206,103),(75,121),(95,121),(115,121),(135,121),(155,121),(212,121),(225,121),(240,121),(265,121),(285,121),(303,121),(318,121))]+[('+3V3',x,y) for x,y in((151,37),(165,37),(180,37),(145,53),(158,55),(189,47),(209,110))]
for i,(n,_,_) in enumerate(JOIN): Cz('100n','power',*((10+i*5,103) if i<21 else (140+(i-21)%4*5,74+(i-21)//4*16)),n)
json.dump({f'C{cc[0]-len(JOIN)+1+i}':q for i,q in enumerate(JOIN)},open(B+'/join.json','w'))      # for eco.py: where they go
# -- for the first power-up --
for i,(n,v) in enumerate((('+1V1','1.1 V'),('VCCAUX','2.5 V'),('VCPU','486 supply'),('GND','GND'),('GND','GND'),('+3V3','3.3 V'))): add(f'TP{i+1}','Connector','TestPoint',v,'TestPoint:TestPoint_Pad_D1.5mm','power',[(1,(112+i*7)*g,31*g)],{1:n})
add('J10','Connector_Generic','Conn_01x02','Bench 5 V','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical','power',[(1,152*g,58*g)],{1:'+5V',2:'GND'})
# ---------- drawing, by gen.py ----------
if OV:
    N={p['ref']:p['nets'] for p in parts if p['ref'] in OV['nets']}; have=lambda: sorted(str(N[r].get(q)) for r,o in OV['nets'].items() for q in o); was=have()
    for r,o in OV['nets'].items(): N[r].update(o)
    assert have()==was                                       # nothing lost, nothing twice
D=SRC[SRC.index(M2):SRC.index(M3)]
a=D.index("SHEETS=["); b=D.index('\n',a)
D=D[:a]+'''SHEETS=['cpu','cpupwr','membuf','sram','fpga1','fpga2','config','zorro','zorro2','isa','isa2','video','hdmi','power']
TIT=dict(cpu='486 socket and control signals',hdmi='HDMI output, Raspberry Pi Pico 2',cpupwr='486 supply voltage, multiplier',membuf='486 address and data buffers',sram='SRAM',fpga1='CPU FPGA',fpga2='Bridge FPGA: Janus and ISA',config='FPGA configuration and JTAG',
  zorro='Zorro connector and buffers',zorro2='Zorro FPGA, II or III',video='Video FPGA and its memory',isa='ISA edge, latches, buffers, DACK',isa2='ISA interrupts, DMA requests',power='Power and battery-backed clock')
'''+D[b+1:]
exec(D)
text('cpu','486 inputs from the FPGA are TTL level and take 3.3 V, the clock too. Pull-ups go to VCPU so that a 3.45 V chip never sees 5 V from them.',14,9,1.6)
text('cpu','WB/WT# low: write-through cache. A30 is not decoded. RDY# and HOLD are not used, only BRDY# and BOFF#. FERR# goes to a shift register as IRQ13; IGNNE# stays off.',14,53.5,1.6)
text('cpu','Middle row: safe levels until the FPGA has loaded, and while the 486 floats its bus.',14,80,1.6)
text('hdmi','The Pico runs full/pico. It stands on headers, so its USB socket stays free for loading; D5 lets USB and card power be on together.',14,10,1.8)
text('hdmi','JP5 fitted: no video on the card. A0000-BFFFF, 3B0-3DF and C0000-C7FFF then belong to a VGA card in an ISA slot. Leave U39 off too if it is not wanted.',14,82,1.8)
text('hdmi','Keep each pair short, side by side and equal, resistors next to the Pico. Picture only: DVI signals, no sound, no display ID.',74,14,1.6)
text('cpupwr','JP3 open: 3.45 V, for any DX4 and 3 V DX2. JP3 fitted: 5 V, for 5 V chips. A chip that grounds VOLDET gets 3.45 V whatever JP3 says; D4 lights at 5 V.',14,12,1.8)
text('cpupwr','JP4: open x3 (DX4-100, DX4-120), fitted x2 (3 V DX2; x4 on Am5x86). A 5 V DX2 has no such pin.',14,44,1.8)
text('cpupwr','0.6 V x (1 + 100k/21k) = 3.46 V',22,16,1.6); text('cpupwr','With 5 V chosen the buck is off and Q3 is on.',92,16,1.6)
text('membuf','LVCH parts hold a floating bus at its last level. U8, U9 are off in reset and turn round for cache invalidation; U10, U11 turn round for reads.',30,9)
text('sram','T1 T2 T2, then two clocks a word in a burst, three at 40 MHz.',14,9); text('sram','Fit chips in pairs, in order: U12+U13 8 MB, U14+U15 16 MB, U34+U35 24 MB, U36+U37 32 MB. The card counts them at power-up.',14,49)
text('fpga1','CPU_CLK = 25, 33.3 or 40 MHz from the PLL; everything else keeps time from X1, through U43.',14,64); text('fpga2','JP1 bus speed: none 25 MHz, A 33 MHz, B 40 MHz. Read at power-up through the shift registers.',44,66,1.6); text('fpga2','JP2 is read by U40: see full/README.md, Accelerators and caches.',94,69,1.6)
text('config','CFG[2:0] = 010: each FPGA loads itself from its own flash. U3 also holds the BIOS, from 200000.',16,9)
text('zorro','On Zorro III, A8-A23 and D0-D15 carry the address first and then 32 bits of data: U17 and U18 turn round.',60,10); text('zorro','These resistors keep the card silent on the bus until the FPGAs are ready.',104,72,1.5)
text('zorro2','U40 finds out from pin 91 (SENSE3) which slot it is in: ground in a Zorro II slot, open in a Zorro III one. JP6 fitted: Zorro II always.',14,9,1.8)
text('zorro2','U45-U49, (A and B) or C, let go of the bus when /FCS rises. U47 drives the slot itself: /SLAVE has 25 ns. The Zorro III specification gives 15 ns.',46,50,1.6)
text('video','U41: VGA. It listens to the bus between U1 and the SRAMs. JP5 (sheet HDMI) tells U1 to leave it alone.',14,9,1.8); text('video','J9 programs U40 and U41, which are in a chain. They keep what they are given: no flash chip.',98,48,1.5); text('video','One driver a clock line.',56,48,1.5)
text('zorro','J1 seen from the component side, fingers down: pin 2 far right, even pins front, odd pins back.',18,74,1.5)
text('isa','U20, U21 hold the address while AD carries data.',56,9); text('isa','U25: code 4 selects no channel, and is what the resistors give before the FPGA has loaded.',94,71,1.5)
text('isa2','Shift order: DRQ7 ... DRQ0, IRQ15 ... IRQ0 (bit 0 is IOCHCK). Spare inputs read jumpers and FERR#, or are tied to GND.',14,11); text('isa2','DMA request lines rest low.',126,48,1.5)
text('power','Test pads',112,28); text('power','C197 to C223: where fast lines change over from one supply area to another',10,96.5); text('power','To test the card outside the Amiga.\nNever connect it in a slot.',142,64)
text('power','3.31 V',12,10); text('power','1.10 V, starts after 3.3 V',64,10); text('power','2.5 V for VCCAUX',12,40); text('power','Clock chip: wired, not used by the logic yet',86,36); text('power','Upper row: U1. Lower row: U2. One 100n beside each supply pin. Each buck sees 10 to 47 uF in total.',12,64)
E1=SRC[SRC.index(M4):SRC.index(M5)]
E1=E1.replace("('A2000 ISA prototype: ' if ISA else 'A2000 bridgeboard prototype: ')","'A2000 486 bridgeboard: '").replace("'Zorro II / Janus / ISA test card, no 386 fitted' if ISA","'Zorro II and III / Janus / ISA / 486' if ISA").replace("Q('2026-12-26')","Q('2026-12-30')")
E1=E1.replace("'Zorro II + ISA prototype card for the A2000 386DX bridgeboard' if ISA","'486 bridgeboard for the Amiga 2000' if ISA").replace("Sheets connect through global labels. Z_ nets are 5 V Zorro signals; F_ nets are 3.3 V FPGA signals.","Sheets connect through global labels. 5 V side: ZS_ Zorro slot, I_ ISA slot, P_ 486. Everything else is 3.3 V.")
E1=E1.replace("X,Y=50.8+(i%2)*139.7,63.5+(i//2)*(66.04 if ISA else 76.2)","X,Y=19.05+(i%4)*97.79,63.5+(i//4)*55.88").replace("['size','101.6','45.72']","['size','88.9','38.1']").replace("Y+46.5","Y+38.9")
exec(E1)
# ---------- pin files, BOM, record for the checks ----------
FAST={'sr_oe_n','sr_we_n','cpu_brdy_n','cpu_ken_n','cpu_eads_n','cpu_clk','dbuf_oe_n','dbuf_to_cpu','abuf_to_cpu','z_slave_n'}
for t,pm,top in (('cpu',CP,['FREQUENCY PORT "clk50" 50.0 MHZ;','FREQUENCY NET "clk" 40.0 MHZ;']),('bridge',BP,['FREQUENCY PORT "clk50" 50.0 MHZ;'])):
    l=['# Generated with the schematic by tools/gen_full.py.']+top
    for p in sorted(pm):
        q=pm[p]; l+=[f'LOCATE COMP "{q}" SITE "{p}";',f'IOBUF PORT "{q}" IO_TYPE=LVCMOS33 PULLMODE='+('DOWN' if q.startswith('lk_in') else 'NONE')+(' DRIVE=8 SLEWRATE=FAST' if q in FAST else '')+';']
    open(ROOT+f'/full/{t}.lpf','w').write('\n'.join(l)+'\n')
for t,m,top in (('zorro',ZM,['FREQUENCY PORT "clk50" 50.0 MHZ;']),('video',VM,['FREQUENCY PORT "clk50" 50.0 MHZ;','FREQUENCY PORT "hclk" 40.0 MHZ;'])):
    l=['# Generated with the schematic by tools/gen_full.py.','SYSCONFIG JTAG_PORT=ENABLE SDM_PORT=DISABLE SLAVE_SPI_PORT=DISABLE MASTER_SPI_PORT=DISABLE I2C_PORT=DISABLE;']+top
    for p in sorted(m): q=m[p]; l+=[f'LOCATE COMP "{q}" SITE "{p}";',f'IOBUF PORT "{q}" IO_TYPE=LVCMOS33 PULLMODE=NONE'+(' DRIVE=8 SLEWRATE=FAST' if t=='video' and re.match(r's_|ld|v_ok',q) or q in('z_slave_n','am_oe_n','d_oe_n') else ' DRIVE=4' if q[:2]=='p_' and q!='p_lreq' else '')+';']
    open(ROOT+f'/full/{t}.lpf','w').write('\n'.join(l)+'\n')
G=collections.OrderedDict()
for p in parts:
    if p['ref'][0]!='#': G.setdefault((p['val'],p['fp']),[]).append(p['ref'])
with open(OUT+'bom.csv','w',newline='') as f:
    w=csv.writer(f,lineterminator='\n'); w.writerow(['Qty','Value','References','Footprint'])
    for (vv,fp),r in G.items(): w.writerow([len(r),vv,' '.join(r),fp])
json.dump({'parts':[{'ref':p['ref'],'nets':p['nets'],'val':p['val'],'fp':p['fp']} for p in parts],'cpu':CP,'bridge':BP,'zorro':ZM,'video':VM},open(B+'/intent.json','w'))
print(len([p for p in parts if p['ref'][0]!='#']),'parts;',len(CP),'and',len(BP),len(ZM),len(VM),'FPGA pins used')
