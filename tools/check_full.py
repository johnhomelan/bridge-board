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
five=lambda n:bool(re.match(r'(ZS|I|P)_',n)) and n not in('P_CLK2',)
ok5={'U5','U6','U7','U8','U9','U10','U11','U16','U17','U18','U19','U20','U21','U22','U23','U24','U25','U26','U27','U28','J1','J4','Q1'}
for n,q in nets.items():
    if five(n):
        for ref,_ in q:
            if ref in('U1','U2','U3','U4','U12','U13','U14','U15','U33','U34','U35','U36','U37'): say('5 V net',n,'on 3.3 V part',ref)
            if ref[0] in'UJQ' and ref not in ok5: say('5 V net',n,'on',ref)
# 386 to SRAM and FPGA: follow every line through its buffer
bus=[2,3,5,6,8,9,11,12,13,14,16,17,19,20,22,23]; fp=[47,46,44,43,41,40,38,37,36,35,33,32,30,29,27,26]
def across(refs,net):
    for u in refs:
        for b,f in zip(bus,fp):
            if pin.get((u,str(b)))==net: return pin[(u,str(f))]
port={v:k for k,v in j['cpu'].items()}; P386={}
src=open(R+'/tools/gen_full.py').read(); P386=dict(re.findall(r'\b([A-P]\d+)=(\S+)',src[src.index("'''A1=VCC"):src.index("P14=VSS'''")+7]))
SR=re.search(r"zip\(range\(1,49\),'([^']*)'",src)[1].split(); sig=lambda u,s:pin[(u,str(SR.index(s)+1))]
LOW=['U12','U14','U34','U36']; HIGH=['U13','U15','U35','U37']; n=0
for k in range(4):                                          # each bank: its own select, both chips, right byte lanes
    if not(pin[('U33',str(4+k))]==sig(LOW[k],'CS#')==sig(HIGH[k],'CS#')): say('bank',k)
    if [sig(LOW[k],'LB#'),sig(LOW[k],'UB#'),sig(HIGH[k],'LB#'),sig(HIGH[k],'UB#')]!=[f'LBE{i}_n' for i in range(4)]: say('byte lanes',k)
    for u in(LOW[k],HIGH[k]):
        if [pin[(u,str(p))] for p in(12,36,13,37)]!=['+3V3','+3V3','GND','GND'] or sig(u,'A18')!='SR_A20' or sig(u,'WE#')!='SR_WE_n' or sig(u,'OE#')!='SR_OE_n': say(u,'power or control')
if (pin[('U33','2')],pin[('U33','3')])!=('LA23','LA24'): say('bank decoder')
for g,s in P386.items():
    m=re.fullmatch(r'(A|D)(\d+)',s)
    if not m: continue
    i=int(m[2]); loc=across(('U8','U9','U10','U11'),pin.get(('U5',g),''))
    if m[1]=='A' and 2<=i<=24:
        q=port[f'la[{i}]'];
        if pin[('U1',q)]!=loc: say('386',s,'does not reach la',i)
        for u in LOW+HIGH:
            if i not in(20,23,24) and sig(u,f'A{i-2}')!=loc: say(u,'address',i)
        n+=1
    if m[1]=='D':
        if pin[('U1',port[f'ld[{i}]'])]!=loc: say('386',s,'does not reach ld',i)
        for u in(LOW if i<16 else HIGH):
            if sig(u,f'IO{i%16}')!=loc: say(u,'data',i)
        n+=1
print(n,'386 address and data lines followed to FPGA and SRAM')
# the two FPGAs' link, crossed; slot fingers to bridge FPGA ports by standard name
bp={v:k for k,v in j['bridge'].items()}
for i in range(6):
    if pin[('U1',port[f'lk_out[{i}]'])]!=pin[('U2',bp[f'lk_in[{i}]'])] or pin[('U2',bp[f'lk_out[{i}]'])]!=pin[('U1',port[f'lk_in[{i}]'])]: say('link',i)
Z={9:('z_slave_n','U19',2,3),11:('z_cfgout_n','U19',5,6)}
zor="GND GND GND GND 5 5 OWN -5 SLAVE 12 CFGOUT CFGIN GND C3 CDAC C1 OVR XRDY INT2 -12".split()
def zpin(name): return [p for p in range(1,101) if pin.get(('J1',str(p)))==name][0]
tz=dict(A1=29,A2=27,A3=26,A4=24,A5=21,A6=23,A7=28,A8=30,A9=32,A10=34,A11=36,A12=38,A13=39,A14=41,A15=43,A16=45,A17=47,A18=52,A19=54,A20=56,A21=58,A22=57,A23=59)   # Amiga Hardware Reference Manual
for a,p in tz.items():
    i=int(a[1:]); q=bp[f'z_ad[{i}]'] if i<16 else bp[f'z_ah[{i}]']
    if zpin('ZS_'+a)!=p: print('note: Zorro',a,'is on pin',zpin('ZS_'+a),'(remembered',p,')')
    if across(('U16','U17'),'ZS_'+a)!=pin[('U2',q)]: say('Zorro',a)
for i in range(16):
    if across(('U18',),f'ZS_D{i}')!=pin[('U2',bp[f'z_ad[{i}]'])]: say('Zorro D',i)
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
print('slot, DMA and interrupt lines followed'); print('PASS' if not bad else f'{bad} problems'); sys.exit(bad!=0)
