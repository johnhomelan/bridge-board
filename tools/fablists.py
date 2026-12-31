# Parts list and placement list in the form PCBWay asks for, and the zip of Gerbers. Run by fab.sh.
# fablists.py [8|16|24|32]: megabytes of memory to have fitted (8).
import csv,sys,os,zipfile,glob
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))+'/'; MB=int(sys.argv[1]) if len(sys.argv)>1 else 8
N={'LFE5U-45F-6TG144C':('Lattice','LFE5U-45F-6TG144C'),'50 MHz 3.3V':('Abracon','ASV-50.000MHZ-EJ-T'),'14.31818 MHz 3.3V':('Abracon','ASV-14.31818MHZ-E-T'),
'W25Q128JVS':('Winbond','W25Q128JVSIQ'),'74LVC245A':('Texas Instruments','SN74LVC245ADWR'),'10029449-111RLF':('Amphenol','10029449-111RLF'),'0.2A PTC':('Bourns','MF-NSMF020-2'),
'SS14':('onsemi','SS14'),'TLV62569PDDC':('Texas Instruments','TLV62569PDDCR'),'2.2u Isat 3A+':('Bourns','SRN4018-2R2M'),'AO3401A':('Alpha & Omega','AO3401A'),'BSS138':('onsemi','BSS138'),
'74LVCH16245A':('Texas Instruments','SN74LVCH16245ADGGR'),'74LVC16245A':('Nexperia','74LVC16245ADGG,118'),'74LVC16373A':('Nexperia','74LVC16373ADGG,118'),'IS61WV204816BLL-10TLI':('ISSI','IS61WV204816BLL-10TLI'),'IS61WV51216BLL-10TLI':('ISSI','IS61WV51216BLL-10TLI'),
'LCMXO2-1200HC-6TG144C':('Lattice','LCMXO2-1200HC-6TG144C'),'LCMXO2-4000HC-6TG144C':('Lattice','LCMXO2-4000HC-6TG144C'),'SN74LVC1G0832DBV':('Texas Instruments','SN74LVC1G0832DBVR'),
'74LVC139A':('Texas Instruments','SN74LVC139ADR'),'74LVC125A':('Texas Instruments','SN74LVC125ADR'),'74AHCT138':('Texas Instruments','SN74AHCT138DR'),'74LVC165A':('Nexperia','74LVC165AD,118'),
'MCP7940N-I/SN':('Microchip','MCP7940N-I/SN'),'CR2032':('Keystone','3002'),'AP2112K-2.5':('Diodes Inc','AP2112K-2.5TRG1'),'120R @100MHz':('Murata','BLM21PG121SN1D'),'47u 10V':('Murata','GRM32ER71A476KE15L')}
CAP={'100n':'0.1 uF 50 V X7R 10%','10u 10V':'10 uF 10 V or more, X5R or X7R','10u':'10 uF 10 V or more, X5R or X7R','1u':'1 uF 16 V or more, X7R','10p C0G':'10 pF 50 V C0G 5%','22u 6.3V':'22 uF 6.3 V or more, X5R'}
NOTE={'CR2032':'Holder only, no battery','TLV62569PDDC':'','0.2A PTC':''}
rows={}; hand=[]
for r in csv.DictReader(open(R+'full/kicad/bom.csv')):
    v,f,refs=r['Value'],r['Footprint'].split(':')[-1],r['References'].split(); d='';m=('','')
    if 'Edge' in f or 'edge' in v or 'TestPoint' in f: continue
    smd=not any(x in f for x in('PinHeader','SIP9','PGA168','Pico','Bracket','Crystal'))
    late=v.startswith('IS61') and '(' in v and int(v.split('for ')[1].split()[0])>MB
    if v.startswith('IS61WV2048'): v='IS61WV204816BLL-10TLI'
    if v in N: m=N[v]; d=v
    elif 'SW_SPST' in f: m=('Omron','B3S-1000'); d='Push switch, surface mount'
    elif f.startswith('LED'): d='LED 0805, green, any maker'; v='LED green'
    elif f.startswith('C_'): d=CAP[v]+', any maker'
    elif f.startswith('R_0805'): d=v.replace(' 1%','')+' ohm 1% 1/8 W, any maker'
    else: d=v
    if not smd or late: hand+=[(v,x,f,'fit later' if late else 'by hand') for x in refs]; continue
    assert m[1] or 'any maker' in d,(v,f)
    k=(m,d,f.split('_Pad')[0]); rows.setdefault(k,[]).extend(refs)
O=R+'full/fab/'; os.makedirs(O,exist_ok=True); key=lambda x:(x.rstrip('0123456789'),int(x[len(x.rstrip('0123456789')):]))
with open(O+'bridgeboard486-parts.csv','w',newline='') as f:
    w=csv.writer(f); w.writerow(['Item','Qty','Reference Designator','Manufacturer','Mfg Part #','Description / Value','Package/Footprint','Type','Instructions'])
    for i,((m,d,p),q) in enumerate(sorted(rows.items(),key=lambda x:key(sorted(x[1],key=key)[0])),1): w.writerow([i,len(q),', '.join(sorted(q,key=key)),m[0],m[1],d,p,'SMD',NOTE.get(d,'')])
    i+=1
    for v,x,p,y in sorted(hand,key=lambda h:key(h[1])): w.writerow(['-',0,x,'','',v,p,'','DO NOT FIT: '+y])
fit={x for q in rows.values() for x in q}; n=0
with open(O+'bridgeboard486-placement.csv','w',newline='') as f:
    w=csv.writer(f); w.writerow(['Designator','Value','Package','Mid X (mm)','Mid Y (mm)','Rotation','Layer'])
    for r in csv.DictReader(open(R+'build/full/fab/pos.csv')):
        if r['Ref'] in fit: w.writerow([r['Ref'],r['Val'].split(' (')[0],r['Package'],r['PosX'][:-3],r['PosY'][:-3],r['Rot'][:-5],r['Side']]); n+=1
assert n==len(fit),(n,len(fit),fit-{r['Ref'] for r in csv.DictReader(open(R+'build/full/fab/pos.csv'))})
with zipfile.ZipFile(O+'bridgeboard486-gerbers.zip','w',zipfile.ZIP_DEFLATED) as z:
    for p in sorted(glob.glob(R+'build/full/fab/g/*')):
        if 'drl_map' not in p: z.write(p,os.path.basename(p))
print(len(rows),'kinds of part,',n,'placed by PCBWay with',MB,'MB;',len(hand),'left for later or by hand')
