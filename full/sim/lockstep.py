# Writes lock.v for gate.sh: each synthesised FPGA beside its Verilog source on the simulated board, fed with the same pins. Every output is compared, and every
# two-way pin: where the source drives, the cells must drive the same; where it does not, they must let go. lockstep.py DIR OUTPUT; CHIPS: only some of them
import json,sys,os
G,OUT=sys.argv[1:3]; o=['''`timescale 1ns/1ps
`default_nettype none
// is this what the other says? A difference has to last 1 ns, so that the order of events within one instant does not count
module same #(parameter W = 1) (input wire [W-1:0] a, g);
    wire [W-1:0] x; genvar k; generate for (k = 0; k < W; k = k + 1) begin : b assign x[k] = (a[k] !== 1'bx) & (a[k] !== g[k]); end endgenerate wire d = |x;
    integer n = 0; always @(posedge d) begin #1 if (d) begin lock.bad = lock.bad + 1; n = n + 1; if (n < 4) $display("FAIL cells differ: %m %h, should be %h at %0t", g, a, $realtime); end end
    always @(a) lock.seen = lock.seen + 1;
endmodule
module known #(parameter W = 1) (input wire [W-1:0] i, output wire [W-1:0] o);
    genvar k; generate for (k = 0; k < W; k = k + 1) begin : b assign #0.01 o[k] = (i[k] === 1'b1); end endgenerate endmodule
module clocks_g (input wire clk50, input wire [1:0] speed, output wire cclk, cpu); assign cclk = tb.b.u_cpu.clk, cpu = tb.b.ck2; endmodule      // the source has made them already
module lock; integer bad = 0, seen = 0;''']
OE={('cpu','la'):'own',('cpu','lbe_n'):'own',('cpu','ld'):'od_oe',('bridge','zx'):'u_j.xoe',('bridge','isa_ad'):'adoe',('bridge','rtc_sda'):None,('zorro','z_am'):'on3 & X.av',('zorro','z_d'):'live & X.dv',('zorro','zx'):'xoe',('video','ld'):'drv',('video','s_d'):'s_doe'}
CK={'clk50','cclk','hclk','cpu_clk'}; INST={'cpu':'u_cpu','bridge':'u_br','zorro':'u_z','video':'u_vid'}; n=0
for t,u in INST.items():
    if t not in os.environ.get('CHIPS',' '.join(INST)).split(): continue
    P=json.load(open(f'{G}/{t}.json'))['modules']['fpga_'+t]['ports']; c=[]; X=f'tb.b.{u}'
    for p,d in P.items():
        w=len(d['bits']); g=f'{t}_{p}'; v=f'[{w-1}:0]'; s=f'{X}.{p}'; o.append(f'  wire {v} {g};'); c.append(f'.{p}({g})')
        if d['direction']=='input': o.append(f'  assign {g} = {s};' if p in CK else f'  known #({w}) i_{g} ({s}, {g});')
        elif d['direction']=='output':
            if p not in CK: n+=w; o.append(f'  same #({w}) c_{g} ({s}, {g});')
        else:
            n+=w; e=OE[t,p]; e="1'b0" if e is None else X+'.'+e.replace('X.',X+'.')
            o.append(f"  wire {v} k_{g}; known #({w}) i_{g} ({s}, k_{g}); wire e_{g} = {e}; assign (weak0, weak1) {g} = (e_{g} === 1'b1) ? {w}'bz : k_{g};")
            o.append(f'  same #({w}) c_{g} ((e_{g} === 1\'b1) ? {s} : k_{g}, {g});')
    o.append(f"  fpga_{t}_g {u} ({', '.join(c)});")
o.append(f'  initial $display("%0d output pins compared", {n});\nendmodule\n`default_nettype wire')
open(OUT,'w').write('\n'.join(o)+'\n')
