#!/usr/bin/env python3
# Puts the registers that take the 486's address (qa in fpga_cpu.v) into the logic cells next to their own pins. At 33 MHz the way from pin to register is the tightest on the
# card, and nextpnr does not look at it. pin_regs.py cpu.json cpu.lpf: changes the netlist before nextpnr sees it.
import json,re,sys,glob,os,importlib.util
def base():
    for m in('yowasp_nextpnr_ecp5',):
        s=importlib.util.find_spec(m)
        if s: return os.path.join(os.path.dirname(s.origin),'share/trellis/database')
    return next(d for d in(os.environ.get('TRELLIS_DB',''),'/usr/share/trellis/database','/usr/local/share/trellis/database') if os.path.isdir(d))
D=base()+'/ECP5/LFE5U-45F/'; pins=json.load(open(D+'iodb.json'))['packages']['TQFP144']
cells=[tuple(map(int,re.match(r'R(\d+)C(\d+)',k).groups())) for k,v in json.load(open(D+'tilegrid.json')).items() if v['type']=='PLC2']
site={int(n):pins[s] for n,s in re.findall(r'LOCATE COMP "la\[(\d+)\]" SITE "(\d+)"',open(sys.argv[2]).read())}
d=json.load(open(sys.argv[1])); m=d['modules']['fpga_cpu']; net=m['netnames']['qa']; off=net.get('offset',0); ff={c['connections']['Q'][0]:c for c in m['cells'].values() if c['type']=='TRELLIS_FF'}
used={(2,60)}; n=0      # there the WE# register sits, on the other clock edge (build.sh)
for i,p in sorted(site.items()):
    c=ff[net['bits'][i-off]]; r,k=min((t for t in cells if t not in used),key=lambda t:abs(t[0]-p['row'])+abs(t[1]-p['col'])); used.add((r,k)); c['attributes']['BEL']=f'X{k}/Y{r}/SLICEC.FF0'; n+=1
assert n==23; json.dump(d,open(sys.argv[1],'w')); print(f'{n} address registers placed beside their pins')
