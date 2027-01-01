// Test bench for the full card: board.v plus models of the 486 pins, the Amiga and three ISA cards.
// The 486 model uses the data sheet's slowest output delays, drives X until then, and checks setup and hold at its inputs.
`timescale 1ns/1ps
`default_nettype none
module tb #(parameter BANKS = 1, parameter VGA = 0, parameter TC = 0, parameter TB = 0, parameter Z3 = 0);          // Z3 = 1: in a Zorro III slot; 2: there, with the jumper for Zorro II
    reg clk = 0; always #10 clk = ~clk;
    integer speed = 2; initial if (!$value$plusargs("speed=%d", speed)) speed = 2; wire c2;    // 0-3: 25, 33, 40, 33 MHz with a clock more; c2 is CLK at the 486
    integer checks = 0, bad = 0; integer t0;
    task check(input ok, input [8*40-1:0] what); begin checks = checks + 1; if (ok !== 1'b1) begin bad = bad + 1; $display("FAIL %0s at %0t", what, $time); end end endtask

    wire rst, boff_, rdy_, ken_, eads_, a20m_, intr, nmi; wire boff_n, rdy_n, ken_n, eads_n, a20m_n;
`ifdef DELAYS
    localparam real TQ = 0, TA = 14, TD = 14;                // the 486 alone; the card adds the rest
`else
    localparam real TQ = 4, TA = 20.5, TD = 20.5;            // FPGA clock to pin; 14 ns after the edge (Intel 271329-003, AMD 20736), plus 6.5 ns of buffer and loaded track
`endif
    assign #(TQ) boff_n = boff_, rdy_n = rdy_, ken_n = ken_, eads_n = eads_, a20m_n = a20m_;   // FPGA clock to pin
     wire [31:4] cia; reg blast_n = 1, ferr_n = 1; wire lock_n; reg lk_ = 1; reg nolock = 0; initial nolock = $test$plusargs("nolock"); assign lock_n = lk_ | nolock; reg flt = 0, ads_n = 1, wr = 0, dc = 0, mio = 0, doe = 0; reg [31:2] a = 0; reg [3:0] be_n = 15; reg [31:0] dout = 0; wire [31:0] din;
    reg zr = 0, as = 1, uds = 1, lds = 1, rd = 1, zdoe = 0; reg [23:1] za = 23'h55555; reg [15:0] zd = 0; wire [15:0] zq; wire slv, cfgo, int2;
    wire [23:0] ia; wire sbhe; wire [15:0] iw; reg [15:0] ir; wire bclk, bale, mr, mw, smr, smw, ior, iow, rf, irst, aen, tc; wire [7:0] dack; reg chrdy = 1; reg [7:0] drq = 0; reg [15:0] irq = 1;
    wire spk; wire [7:0] post, fights;
    wire io16 = ~(~aen & (ia[9:0] == 10'h334));
    board #(.ROM_BYTES(1024), .BANKS(BANKS), .TC(TC), .TB(TB)) b (.clk(clk), .jp_n(~speed[1:0]), .jp_io_n(BANKS != 4), .jp_vga_n(VGA != 0), .p_d(p_d), .p_ctl(p_ctl), .p_clk(p_clk), .p_lreq(p_lreq), .ck2(c2), .c_reset(rst), .c_boff_n(boff_), .c_brdy_n(rdy_), .c_ken_n(ken_), .c_eads_n(eads_), .c_a20m_n(a20m_), .c_ia(cia), .c_blast_n(blast_n), .c_ferr_n(ferr_n), .c_lock_n(lock_n), .c_intr(intr), .c_nmi(nmi), .c_float(flt), .c_ads_n(ads_n), .c_wr(wr), .c_dc(dc), .c_mio(mio),
        .c_a(a), .c_be_n(be_n), .c_do(dout), .c_doe(doe), .c_di(din), .z_rst_n(zr), .z_as_n(as), .z_uds_n(uds), .z_lds_n(lds), .z_read(rd), .z_doe(zdoe), .z_cfgin_n(1'b0), .z_a(za), .z_do(zd), .z3_bus(Z3 != 0), .jp_z2_n(jpz2), .z_fcs_n(fcs), .z_ds1_n(ds1), .z_ds0_n(ds0), .z_berr_n(1'b1), .z_fc(zfc), .z_ma(z3a), .z_md(z3d), .z_mad(z3o), .z3_ad(z3i), .z_dtack(dtk), .z_cinh(cinh),
        .z_di(zq), .z_slave_n(slv), .z_cfgout_n(cfgo), .z_int2(int2), .i_a(ia), .i_sbhe_n(sbhe), .i_dw(iw), .i_dr(ir), .i_bclk(bclk), .i_bale(bale), .i_memr_n(mr), .i_memw_n(mw), .i_smemr_n(smr), .i_smemw_n(smw),
        .i_ior_n(ior), .i_iow_n(iow), .i_refresh_n(rf), .i_reset(irst), .i_aen(aen), .i_tc(tc), .i_dack_n(dack), .i_iochrdy(chrdy), .i_memcs16_n(1'b1), .i_iocs16_n(io16), .i_drq(drq), .i_irq(irq),
        .speaker(spk), .post(post), .fights(fights));

    // ---------------------------------------------------------------- the wires to the Pico: bytes are taken as the strobes turn over
    wire [7:0] p_d; wire p_ctl, p_clk; reg p_lreq = 0; reg [7:0] pb; integer ndot = 0, nctl = 0, nhead = 0, vbad = 0, cn = 0, dots = 0, vi; reg [7:0] ctb [0:4]; reg [17:0] pcol [0:255]; reg [7:0] fb [0:4095];
    always @(p_clk) if ($time > 1000) begin #4 pb = p_d; if (dots < 4096) fb[dots] = pb; dots = dots + 1; ndot = ndot + 1; end
    always @(p_ctl) if ($time > 1000) begin #4 ctb[cn] = p_d; cn = cn + 1; nctl = nctl + 1; if (cn == 1 && ctb[0] != 8'hA2 && ctb[0] != 8'hA3) begin vbad = vbad + 1; cn = 0; end
        if (ctb[0] == 8'hA2 && cn == 4) begin cn = 0; nhead = nhead + 1; dots = 0; end if (ctb[0] == 8'hA3 && cn == 5) begin cn = 0; pcol[ctb[1]] = {ctb[2][5:0], ctb[3][5:0], ctb[4][5:0]}; end end
    function [31:0] vw_(input [17:0] o); vw_ = {b.vram[{o, 1'b1}], b.vram[{o, 1'b0}]}; endfunction          // all planes of an address
    reg [31:0] vr_; task vrate(input wr_, input integer size, input [31:0] base, input [8*20-1:0] name); integer n_, t0; reg [31:0] ad; begin t0 = $time;
        for (n_ = 0; n_ < 1000; n_ = n_ + 1) begin ad = base + n_ * size; bus(1, 1, wr_, {ad[31:2], 2'b00}, (size == 4) ? 4'hF : (size == 2) ? (ad[1] ? 4'hC : 4'h3) : 4'd1 << ad[1:0], {4{n_[7:0]}}); end
        $display("  %0s %0s, %0d bits: %0d kB/s", name, wr_ ? "write" : "read ", size * 8, (1000 * size * 1000) / (($time - t0) / 1000)); end endtask
    task iow_(input [15:0] port, input [15:0] d); bus(0, 1, 1, {16'd0, port[15:2], 2'b00}, port[1] ? 4'b1100 : 4'b0011, {2{d}}); endtask
    task dvw(input [15:0] d); begin bus(0, 1, 1, 32'h1D0, 4'b0001, {24'd0, d[15:8]}); bus(0, 1, 1, 32'h1CC, 4'b1000, {d[7:0], 24'd0}); end endtask      // the data port 1CF, high half first as the 486 does
    task vr3(input [15:0] port, input [7:0] ix, input [7:0] d); begin bus(0, 1, 1, {16'd0, port[15:2], 2'b00}, port[1] ? 4'b1100 : 4'b0011, {d, ix, d, ix}); end endtask

    // ---------------------------------------------------------------- ISA cards
    reg [7:0] card [0:255]; integer dmacyc = 0, isacyc = 0, tcs = 0; integer dleft = 0, dch = 1; reg din_dir = 1; reg [15:0] seq = 0; reg [15:0] got [0:63]; integer ngot = 0; reg dgap = 0; integer fallt = 0;
    always @* begin
        ir = 16'hFFFF;
        if (~mr & rf & ia[23:16] == 8'h0E) ir = {8'hFF, card[ia[7:0]]};
        else if (~ior & ~aen) case (ia[9:0]) 10'h334: ir = 16'hBEEF; 10'h336: ir = 16'hFF5A; 10'h337: ir = 16'hFFA7; default: ir = 16'hFFFF; endcase
        else if (~ior & aen) ir = seq;
    end
    always @(posedge mw) if (rf & ia[23:16] == 8'h0E) card[ia[7:0]] <= iw[7:0];
    wire anys = ~(ior & iow & mr & mw);
    always @(posedge anys) begin fallt = $time; if (aen) begin dmacyc = dmacyc + 1; check(~dack == (8'd1 << dch), "right DACK"); check(dleft > 0, "DMA only when asked"); check(mr & mw, "no memory strobe in DMA"); end else if (rf) begin isacyc = isacyc + 1; check(&dack, "no DACK in a normal cycle"); end end
    always @(negedge anys) if ($time > 1000 && fallt > 0) check($time - fallt > 170, "strobe width");
    always @(posedge ior or posedge iow) if (aen & (dleft > 0)) begin
        if (~din_dir) begin got[ngot] = iw; ngot = ngot + 1; end else seq = seq * 5 + 16'h1357;
        if (tc) tcs = tcs + 1; dleft = dleft - 1; drq[dch] = 0; #900; if (dleft > 0) drq[dch] = 1;
    end
    task arm(input integer ch, input integer n, input dir); begin dch = ch; dleft = n; din_dir = dir; seq = 16'h1234; ngot = 0; tcs = 0; drq = 0; drq[ch] = 1; end endtask

    // ---------------------------------------------------------------- 486 pins. The 486 sees its clock edge 2.5 ns before the FPGA does
    reg [31:0] v; integer waits, ncyc = 0; reg [7:0] vector; reg [31:0] ln [0:3]; reg filled; integer clocks;
    localparam real TX = 3.0;
    // read data must stand 5 ns before the edge and 3 ns after it
    realtime tdi = 0, tr_ = 0;
`ifdef DELAYS
    always @(din) begin tdi = $realtime; if (tr_ > 0 && $realtime - tr_ < 3) check(0, "read data held 3 ns"); end
`endif
    wire [1:0] one_wait = (speed >= 2) ? 2 : 1;              // every SRAM cycle is T1 T2 T2, and one more T2 at 40 MHz or with both jumpers
    wire [1:0] wr_wait = (speed == 3) ? 2 : 1;               // but a write is no longer at 40 MHz
    task edge1; @(posedge c2); endtask
    // setup and hold of what the card drives
    realtime cf = 0; always @(boff_n) cf = $realtime;
    realtime ce = 0, cb = 0, ck = 0, ch = 0; always @(rdy_n) begin cb = $realtime; if (~rst & $realtime - ce < 3) check(0, "BRDY# hold"); end always @(ken_n) begin ck = $realtime; if (~rst & $realtime - ce < 3) check(0, "KEN# hold"); end
    always @(eads_n) ch = $realtime;
    always @(posedge c2) begin ce = $realtime; if (~rst) begin if (!(ce - cb >= 5 & ce - ck >= 5 & ce - ch >= 5 & ce - cf >= 5)) check(0, "BRDY#, KEN#, EADS# setup"); if (^{rdy_n, ken_n, eads_n, a20m_n, boff_n} === 1'bx) check(0, "unknown input"); end end
    // a line in the 486's cache, for the invalidation tests
    reg [27:0] ctag; reg cval = 0; integer ninv = 0, neads = 0;
    always @(posedge c2) if (~rst & ~eads_n) begin neads = neads + 1; check(flt, "EADS# only while the bus is given away"); if (cval && cia == ctag) begin cval = 0; ninv = ninv + 1; end end
    time mark = 0;
    task align; if ($time != mark) begin @(posedge c2); #0; end endtask
    // BOFF#: everything floats after the edge that sees it; the cycle, if there was one, starts again afterwards
    integer nboff = 0, nagain = 0;
    task floated; begin nboff = nboff + 1; flt <= #20 1; ads_n <= #20 1'bz; a <= #20 30'bz; be_n <= #20 4'bz; wr <= #20 1'bz; dc <= #20 1'bz; mio <= #20 1'bz; blast_n <= #20 1'bz; doe <= #20 0;
        while (~boff_n) edge1; flt <= #3 0; ads_n <= #4 1; blast_n <= #4 1; end endtask
    task state(input dummy); begin align; edge1; if (~boff_n) floated; mark = $time; end endtask       // one idle clock
    task pass(input integer ns); begin : p time e; e = $time + ns; while ($time < e) state(0); end endtask   // time goes by, the 486 idle but answering BOFF#
    // c = 1: a cacheable read, which becomes a line fill of four words if KEN# says so
    task cyc(input c, input m, input d, input w, input [31:0] adr, input [3:0] be, input [31:0] wd); begin : t
        reg r, kp, bo; reg [31:0] ad; integer k, w1;
        align; ad = adr; bo = 1; while (bo) begin bo = 0; clocks = 0; if (m & ~a20m_n) ad[20] = 0;
        a <= #TX 30'bx; a <= #TA ad[31:2]; be_n <= #TX 4'bx; be_n <= #TA ~be; ads_n <= #TX 1'bx; ads_n <= #TA 0; wr <= #TX 1'bx; wr <= #TA w; dc <= #TX 1'bx; dc <= #TA d; mio <= #TX 1'bx; mio <= #TA m; blast_n <= #TX 1'bx;
        edge1; if (~boff_n) bo = 1; kp = ken_n; if (~bo) begin ads_n <= #TX 1'bx; ads_n <= #TA 1; if (w) begin doe <= #TX 1; dout <= #TX 32'bx; dout <= #TD wd; end
        blast_n <= #TX 1'bx; blast_n <= #TA ~(c & ~kp);  if (c & ~kp) blast_n <= #TA 1; else blast_n <= #TA 0; end
        waits = 0; r = 0; filled = 0; clocks = 1; k = 0;
        while (!r & !bo) begin
            edge1; clocks = clocks + 1; r = ~rdy_n; v = (TQ == 0 && $realtime - tdi < 5) ? 32'bx : din; if (r & ~w) tr_ = $realtime; if (~boff_n) begin bo = 1; r = 0; check(k == 0, "BOFF# in a burst"); end
            if (r) begin
                if (k == 0) filled = c & ~kp;
                ln[ad[3:2]] = v; if (filled && k < 3) begin k = k + 1; r = 0; ad[3:2] = adr[3:2] ^ k; a <= #TX 30'bx; a <= #TA ad[31:2]; blast_n <= #TX 1'bx; blast_n <= #TA (k != 3); end
            end else if (k == 0 && !bo) begin waits = waits + 1; if (c & blast_n !== ~ken_n) begin blast_n <= #TX 1'bx; blast_n <= #TA ~ken_n; end end
            kp = ken_n; if (rst) r = 1;
            if (waits > 3000) begin check(0, "BRDY# never came"); $display("   cycle: mio %b dc %b wr %b addr %h be %b  fsm %0d bs %0d lk_busy %b lk_v %b i_req %b dma st %0d pend %b", m, d, w, ad, be, b.u_cpu.st, b.u_cpu.bs, b.u_cpu.lk_busy, b.u_cpu.lk_v, b.u_cpu.i_req, b.u_cpu.u_c.u_d.st, b.u_cpu.pend); r = 1; end end
        if (bo) begin nagain = nagain + 1; floated; end end
        if (w) begin doe <= #TX 0; dout <= #TX 32'bx; end
        if (filled) begin ctag = adr[31:4]; cval = 1; v = ln[adr[3:2]]; end
        ncyc = ncyc + 1; mark = $time;
    end endtask
    // the line cache in the CPU FPGA: what it holds must be what the SRAMs hold, always
    function integer lclk(input h); lclk = ((speed >= 2) ? 13 : 9) - (h ? 2 : 0); endfunction
    integer lcn, lcb; reg [31:0] lcx; task lcsame(input [8*40-1:0] what); integer l; begin lcn = 0; lcb = 0; for (l = 0; l < 4096; l = l + 1) if (b.u_cpu.u_lc.tag[l >> 2][11] !== 1'b0) begin lcn = lcn + 1;
        lcx = {b.u_cpu.u_lc.lane[3].m[l], b.u_cpu.u_lc.lane[2].m[l], b.u_cpu.u_lc.lane[1].m[l], b.u_cpu.u_lc.lane[0].m[l]}; if (lcx !== b.ram[{b.u_cpu.u_lc.tag[l >> 2][10:0], l[11:0]}]) lcb = lcb + 1; end
        check(lcb == 0, "line cache and SRAM hold the same"); if (lcb != 0) $display("     %0s: %0d of %0d words", what, lcb, lcn); end endtask
    // a read or a fill, compared with the SRAMs; h: 1 from the line cache, 0 not, 2 may be either
    task lcrd(input [31:0] ad, input integer h); integer l; begin fill(ad); ok = filled; for (l = 0; l < 4; l = l + 1) if (ln[l] !== b.ram[{ad[24:4], l[1:0]}]) ok = 0; check(ok, "line cache: right words"); if (h == 2) check(clocks == lclk(0) || clocks == lclk(1), "line cache: clocks"); else check(clocks == lclk(h), h ? "line cache: a hit" : "line cache: a miss"); end endtask
    integer lct [0:15]; integer lci, lcj, lck; reg [31:0] lca; function [31:0] lcad(input integer t, input integer l, input integer w_); lcad = 32'h53000 + l * 16 + w_ * 4 + (t == 1 ? 32'h4000 : t == 2 ? 32'h100000 : t == 3 ? 32'h408000 : 0); endfunction
    reg [31:0] v0; task two(input [31:0] ad); begin align; a <= #TX 30'bx; a <= #TA ad[31:2]; be_n <= #TA 0; ads_n <= #TX 1'bx; ads_n <= #TA 0; wr <= #TA 0; dc <= #TA 1; mio <= #TA 1; blast_n <= #TA 1; edge1; ads_n <= #TX 1'bx; ads_n <= #TA 1;
        waits = 0; edge1; while (rdy_n) begin edge1; waits = waits + 1; end v0 = din; a <= #TX 30'bx; a <= #TA ad[31:2] ^ 1; blast_n <= #TX 1'bx; blast_n <= #TA 0; edge1; while (rdy_n) edge1; v = din; ncyc = ncyc + 1; mark = $time; end endtask
    task bus(input m, input d, input w, input [31:0] ad, input [3:0] be, input [31:0] wd); cyc(0, m, d, w, ad, be, wd); endtask
    task fill(input [31:0] ad); cyc(1, 1, 1, 0, ad, 15, 0); endtask
    task mw32(input [31:0] ad, input [31:0] d); bus(1, 1, 1, ad, 15, d); endtask
    task mr32(input [31:0] ad); bus(1, 1, 0, ad, 15, 0); endtask
    task iob(input [15:0] p, input [7:0] d); bus(0, 1, 1, p, 4'd1 << p[1:0], {4{d}}); endtask
    reg [7:0] q; task iib(input [15:0] p); begin bus(0, 1, 0, p, 4'd1 << p[1:0], 0); q = v >> (8 * p[1:0]); end endtask
    reg gap = 0; integer igap = 4, nb0;
    task inta; begin bus(0, 0, 0, 4, 1, 0); nb0 = nboff; repeat (igap) state(0); if (nboff != nb0) gap = 1; bus(0, 0, 0, 0, 1, 0); vector = v[7:0]; end endtask

    // ---------------------------------------------------------------- Amiga, 7.09 MHz, not in step with clk
    reg [15:0] zv; reg zbusy = 0;
    reg fcs = 1, ds1 = 1, ds0 = 1, z3a = 0, z3d = 0, jpz2 = (Z3 != 2); reg [2:0] zfc = 5; reg [31:0] z3o = 0, z3v; wire [31:0] z3i; wire dtk, cinh; integer zdl = 0, z3max = 0, z3n = 0; realtime z3t, z3b = 0;
    // A Zorro III cycle as short as the specification lets the bus controller make it: address out 15 ns before /FCS and 10 after, strobes 40 ns after it
    task z3cyc(input [31:0] ad, input r, input [3:0] ds, input [31:0] d, input lock, input mine); begin
        za = {16'd0, ad[7:2], ~lock}; za[23:8] = 16'hxxxx; z3o = ad; z3a = 1; rd = r; zfc = 5; #15 fcs = 0; z3t = $realtime; #10 z3a = 0; z3o = 32'hx; #15 check(slv == ~mine, "Zorro III: /SLAVE within 25 ns"); `ifndef DELAYS
        check(cinh == mine, "not to be cached");
`endif
       
        if (~r) begin z3o = d; z3d = 1; end #(zdl) zdoe = 1; #10 {uds, lds, ds1, ds0} = ~ds; if (mine) begin fork : w begin wait (dtk); check(cinh, "/CINH before /DTACK"); disable w; end begin #2000 check(0, "/DTACK"); disable w; end join
            #10 z3v = z3i; end else #300; fcs = 1; {uds, lds, ds1, ds0} = 15; zdoe = 0; if ($realtime - z3t > z3max) z3max = $realtime - z3t; z3b = z3b + ($realtime - z3t); z3n = z3n + 1;
        #15 z3d = 0; if (b.amo === 1'b0) check(~b.amd, "Zorro III: off the bus after 15 ns"); if (b.dio === 1'b0) check(~b.did, "Zorro III: off the bus after 15 ns"); z3o = 32'hx; rd = 1; #10; end endtask
    wire [31:0] Z3B = 32'h40000000;
    task zcyc(input [23:0] ad, input r, input u, input l, input [15:0] d);
        if (Z3 == 1 && ad[23:19] == 4) begin zbusy = 1; z3cyc(Z3B | ad[18:0], r, ad[1] ? {2'b00, u, l} : {u, l, 2'b00}, {2{d}}, 1'b0, 1'b1); zv = ad[1] ? z3v[15:0] : z3v[31:16]; zbusy = 0; end else zcyc2(ad, r, u, l, d);
    endtask
    task zcyc2(input [23:0] ad, input r, input u, input l, input [15:0] d); begin
        zbusy = 1; za = ad[23:1]; rd = r; #70.5; #70.5; as = 0; if (r) begin uds = ~u; lds = ~l; end #35 check(~slv, "/SLAVE within 35 ns"); #35.5; if (~r) zd = d; zdoe = 1; #70.5;
        if (~r) begin uds = ~u; lds = ~l; end #211; zv = zq; as = 1; uds = 1; lds = 1; #35 zd = 16'hxxxx; #35.5 zdoe = 0; rd = 1; zbusy = 0; end endtask
    // an accelerator's cycle: data and strobes together with /AS
    task zfast(input [23:0] ad, input [15:0] d); if (Z3 == 1) zcyc(ad, 0, 1, 1, d); else begin zbusy = 1; za = ad[23:1]; rd = 0; zd = d; #140 as = 0; uds = 0; lds = 0; zdoe = 1; #400 as = 1; uds = 1; lds = 1; #35 zd = 16'hxxxx; zdoe = 0; rd = 1; #35 zbusy = 0; end endtask
    localparam Z = 24'h200000;
    // The Janus locks: a byte is free with bit 7 clear. The Amiga takes it with TAS, a read and a write in one /AS; the 486 with XCHG, two locked cycles.
    task ztas(input [23:0] ad, output got); reg [7:0] b8; if (Z3 == 1) begin zbusy = 1; z3cyc(Z3B | ad[18:0], 1, 4'b1000 >> ad[1:0], 0, 1'b1, 1'b1); b8 = z3v >> (8 * (3 - ad[1:0])); got = ~b8[7]; z3cyc(Z3B | ad[18:0], 0, 4'b1000 >> ad[1:0], {4{b8 | 8'h80}}, 1'b1, 1'b1); za[1] = 1; zbusy = 0; end else begin zbusy = 1; za = ad[23:1]; rd = 1; #141 as = 0; uds = ad[0]; lds = ~ad[0]; #70.5 zdoe = 1; #281.5 b8 = ad[0] ? zq[7:0] : zq[15:8]; got = ~b8[7]; uds = 1; lds = 1; zdoe = 0; #141 rd = 0; #70.5 zd = {2{b8 | 8'h80}}; zdoe = 1;
        #70.5 uds = ad[0]; lds = ~ad[0]; #211 as = 1; uds = 1; lds = 1; #35 zd = 16'hxxxx; #35.5 zdoe = 0; rd = 1; zbusy = 0; end endtask
    task xchg(input [31:0] ad, output got); begin align; lk_ <= #TX 1'bx; lk_ <= #TA 0; bus(1, 1, 0, ad, 4'd1 << ad[1:0], 0); got = ~v[8 * ad[1:0] + 7]; bus(1, 1, 1, ad, 4'd1 << ad[1:0], 32'hFFFFFFFF); lk_ <= #TX 1'bx; lk_ <= #TA 1; end endtask
    integer owner = 0, both = 0, wins1 = 0, wins2 = 0; reg g1, g2;
    task zreg(input [12:0] r, input [7:0] d); zcyc(Z + 24'h7E000 + r, 0, 0, 1, {8'h00, d}); endtask

    task zc(input [23:0] ad, input r, input u, input l, input [15:0] d); fork zcyc(ad, r, u, l, d); pass(650); join endtask    // a cycle of the Amiga's, the 486 idle but answering BOFF#
    reg [23:0] lkad; reg zfin; integer n3 = 0, n3l; always @(posedge b.u_cpu.irq3_stb) n3 = n3 + 1;
    integer k1, k2, nstale, nold, pcseen = 0, amseen = 0; reg [7:0] pe [0:15], ze [0:15];
    // the whole copy against the real memory, once all is quiet
    task copies(input [255:0] what); begin pass(1500); same(what); check(b.u_cpu.owr == 0, "no write of the 486's unaccounted for"); end endtask
    integer ngood = 0; always @(posedge b.u_cpu.cp_ok) begin ngood = ngood + 1; #1 same("the copy is complete before it is used"); end
    task same(input [319:0] what); integer w, n; reg [15:0] m, c; begin n = 0;
        for (w = 16'h2000; w < 16'hF000; w = w + 1) begin m = {b.u_br.u_j.u_ram.lane[1].u.mem[w], b.u_br.u_j.u_ram.lane[0].u.mem[w]}; c = w[0] ? {b.u_cpu.u_cp.lane[3].m[w >> 1], b.u_cpu.u_cp.lane[2].m[w >> 1]} : {b.u_cpu.u_cp.lane[1].m[w >> 1], b.u_cpu.u_cp.lane[0].m[w >> 1]};
            if (m !== c) begin n = n + 1; if (n < 4) $display("   word %h: %h, the copy has %h", w[15:0], m, c); end end
        check(n == 0, what); end endtask
    integer i, j; reg [31:0] x; reg ok; reg [15:0] s; integer w1, w2; reg [7:0] c1;
    reg [7:0] pat;
    // A30 and A31 are only pulled down when the 486 lets go: the card must give them time before EADS#
    realtime tboff = 0; always @(negedge boff_n) tboff = $realtime; always @(negedge eads_n) if (~boff_n) check($realtime - tboff > 400, "EADS# leaves A30 and A31 time to fall");
    initial begin
        for (i = 0; i < 262144; i = i + 1) b.flash[i] = 8'hFF;
        b.flash[0] = 8'h42; b.flash[1] = 8'h42; b.flash[2] = 8'h00; b.flash[3] = (VGA == 2) ? 8'hF8 : 8'hF0;     // shadow F0000-FFFFF
        for (i = 0; i < 1024; i = i + 1) b.flash[4 + i] = i * 7 + (i >> 8);
        pass(3007); zr = 1; pass(20000); 
        zcyc(24'hE80000, 1, 1, 1, 0); check(zv[15:12] == ((Z3 == 1) ? 4'h8 : 4'hC), "autoconfig type"); zcyc(24'hE80002, 1, 1, 1, 0); check(zv[15:12] == 4'h4, "512 KB"); zcyc(24'hE80004, 1, 1, 1, 0); check(zv[15:12] == 4'h9, "product");
        zcyc(24'hE80008, 1, 1, 1, 0); check(zv[15:12] == ((Z3 == 1) ? 4'hE : (BANKS == 4) ? 4'hF : 4'h7), "memory or I/O space, by jumper");
        if (Z3 == 1) begin z3cyc(32'h40000000, 1, 15, 0, 0, 0); zcyc(24'hE80048, 0, 1, 0, 16'h0000); #300 check(cfgo, "not yet configured"); zcyc(24'hE80044, 0, 1, 1, 16'h4000); #300 check(~cfgo, "configured"); end
        else begin zcyc(24'hE8004A, 0, 1, 1, 16'h0000); zcyc(24'hE80048, 0, 1, 1, 16'h2000); #300 check(~cfgo, "configured"); end
        pass(1500000);                                              // the shared RAM clears itself: 65536 clocks
        zreg(13'h1FF7, 8'h10); zreg(13'h1FF9, 8'h00); zreg(13'h1FFD, 8'hFE); pass(2000); check(rst, "486 held until released");
        zcyc(Z + 24'h7FFF5, 1, 0, 1, 0);                       // reading 1FF5 lets the PC go
        while (rst) edge1; check(((b.u_cpu.isa_irq ^ b.u_br.irq) & 16'hFEF9) === 0, "interrupt lines known at the start");
        // the edge just passed was the first to see RESET low: a state starts there
        repeat (10) state(0);
        // ---- first fetch from the top of memory, then the shadowed ROM
        bus(1, 0, 0, 32'hFFFFFFF0, 15, 0); check(v == {b.flash[4+1011], b.flash[4+1010], b.flash[4+1009], b.flash[4+1008]}, "reset vector");
        bus(1, 0, 0, 32'h000FFFF0, 15, 0); check(v == {b.flash[4+1011], b.flash[4+1010], b.flash[4+1009], b.flash[4+1008]}, "same in low memory"); check(waits == (speed >= 2 ? 4 : 2), "ROM wait states");
        bus(1, 0, 0, 32'h000FFC04, 15, 0); check(v == {b.flash[4+7], b.flash[4+6], b.flash[4+5], b.flash[4+4]}, "start of the loaded image");
        mw32(32'h000FFC04, 32'h0); mr32(32'h000FFC04); check(v == {b.flash[4+7], b.flash[4+6], b.flash[4+5], b.flash[4+4]}, "ROM cannot be written");
        // ---- line fills: four words in nine clocks from any starting word, seven when the FPGA's line cache has them; nothing but SRAM is cached
        for (i = 0; i < 4; i = i + 1) mw32(32'h3000 + 4*i, 32'hC0DE0000 + i);
        for (j = 0; j < 4; j = j + 1) begin fill(32'h3000 + 4*j); check(filled && clocks == lclk(j != 0), "line fill, nine clocks, thirteen at 40 MHz; two less from the line cache"); ok = 1; for (i = 0; i < 4; i = i + 1) if (ln[i] !== 32'hC0DE0000 + i) ok = 0; check(ok && v == 32'hC0DE0000 + j, "burst data"); end
        fill(32'h00100000); check(filled, "cached above 1 MB"); fill(32'h0009FFF0); check(filled, "cached to 640K"); fill(32'h000FFFF0); check(~filled, "ROM copy not cached"); fill(32'h000D0000); check(~filled, "shared memory not cached"); fill(32'h000B8000); check(~filled, "nor the screen"); fill(32'h000E0000); check(~filled, "nor ISA memory");
        cval = 0;
        // ---- RAM: back-to-back cycles, no waits, byte lanes, both sides of 1 MB
        for (i = 0; i < 64; i = i + 1) begin mw32(32'h1000 + 4*i, 32'h01010101 * i ^ 32'hA5C33C5A); check(waits == wr_wait, "RAM write wait states"); end
        ok = 1; for (i = 0; i < 64; i = i + 1) begin mr32(32'h1000 + 4*i); if (v !== (32'h01010101 * i ^ 32'hA5C33C5A) || waits != one_wait) ok = 0; end check(ok, "RAM read back, wait states");
        mw32(32'h2000, 32'h11223344); for (i = 1; i < 16; i = i + 1) begin mw32(32'h2000, 32'h11223344); bus(1, 1, 1, 32'h2000, i, 32'hAABBCCDD); mr32(32'h2000); x = 32'h11223344;
            for (j = 0; j < 4; j = j + 1) if (i[j]) x[8*j +: 8] = 32'hAABBCCDD >> (8*j); check(v == x, "byte lanes"); end
        mw32(32'h00200000, 32'hDEAD0001); mw32(32'h007FFFFC, 32'hDEAD0002); mw32(32'h0009FFFC, 32'hDEAD0003); mr32(32'h00200000); check(v == 32'hDEAD0001, "2 MB"); mr32(32'h007FFFFC); check(v == 32'hDEAD0002, "top of 8 MB"); mr32(32'h0009FFFC); check(v == 32'hDEAD0003, "top of 640K");
        mr32(32'h80001000); check(v == 32'hFFFFFFFF, "nothing above 2 GB");
        // ---- size of memory: found at power-up, reported in CMOS, nothing beyond it and no ISA cycle either
        check(b.u_cpu.banks == BANKS, "banks counted"); for (i = 0; i < BANKS; i = i + 1) begin mw32(32'h800000*i + 32'h600000, 32'hBA000000 + i); mw32(32'h800000*i + 32'h7FFFF8, 32'hBB000000 + i); end
        ok = 1; for (i = 0; i < BANKS; i = i + 1) begin mr32(32'h800000*i + 32'h600000); if (v !== 32'hBA000000 + i || waits != one_wait) ok = 0; mr32(32'h800000*i + 32'h7FFFF8); if (v !== 32'hBB000000 + i) ok = 0; end check(ok, "every bank, no overlap");
        iob(16'h70, 8'h31); iib(16'h71); c1 = q; iob(16'h70, 8'h30); iib(16'h71); check({c1, q} == BANKS * 8192 - 1024, "KB above 1 MB in CMOS"); iob(16'h70, 8'h35); iib(16'h71); c1 = q; iob(16'h70, 8'h34); iib(16'h71); check({c1, q} == ((BANKS > 2) ? (BANKS - 2) * 128 : 0), "64K blocks above 16 MB");
        i = isacyc; mr32(32'h01FFFFF0); if (BANKS < 4) begin check(v == 32'hFFFFFFFF, "nothing at 32 MB"); check(isacyc == i, "and not on the ISA bus"); end
        // ---- A20
        mw32(32'h00000500, 32'h1); mw32(32'h00100500, 32'h2); mr32(32'h500); check(v == 1, "A20 open"); iob(16'h64, 8'hDD); #200 check(~a20m_n, "A20M# to the 486"); mr32(32'h00100500); check(v == 1, "A20 closed wraps"); iob(16'h92, 8'h02); mr32(32'h00100500); check(v == 2, "port 92 opens it"); iob(16'h64, 8'hDF); iob(16'h92, 0); #200 check(a20m_n, "A20M# off");
        // ---- shared memory, both ways
        mw32(32'hB8000, 32'h07420741); check(waits > 0, "shared memory waits"); pass(700); zcyc(Z + 24'h10000, 1, 1, 1, 0); check(zv == 16'h4107, "Amiga sees colour text"); zcyc(Z + 24'h10002, 1, 1, 1, 0); check(zv == 16'h4207, "second character");
        zcyc(Z + 24'h00010, 0, 1, 1, 16'h1234); mr32(32'hD0010); check(v[15:0] == 16'h3412, "PC sees the Amiga's buffer"); bus(1, 1, 1, 32'hD0010, 4'b0100, 32'h00990000); mr32(32'hD0010); check(v == 32'h00993412, "byte write to the buffer");
        zcyc(Z + 24'h7FFF1, 1, 0, 1, 0); check(zv[1], "colour memory event"); check(~zv[0], "no mono event");
        iob(16'h3D4, 8'h0E); iob(16'h3D5, 8'h77); zcyc(Z + 24'h7E2C1 + 28, 1, 0, 1, 0); check(zv[7:0] == 8'h77, "CRTC register 14 for the Amiga"); zcyc(Z + 24'h7FFF1, 1, 0, 1, 0); check(zv[3], "colour CRTC event"); iib(16'h3D5); check(q == 8'h77, "CRTC register reads back");
        bus(0, 1, 1, 32'h3D4, 4'b0011, 32'h0000120F); iib(16'h3D5); check(q == 8'h12, "word write to index and data");
        // ---- ISA: 8-bit memory split four ways, 16 and 8-bit ports
        mw32(32'hE0040, 32'h89ABCDEF); mr32(32'hE0040); check(v == 32'h89ABCDEF, "32 bits to an 8-bit card"); check({card[67], card[66], card[65], card[64]} == 32'h89ABCDEF, "right bytes on the card"); i = isacyc;
        bus(0, 1, 0, 32'h334, 4'b0011, 0); check(v[15:0] == 16'hBEEF, "16-bit port"); check(isacyc == i + 1, "in one ISA cycle"); bus(0, 1, 0, 32'h334, 4'b1100, 0); check(v[31:16] == 16'hA75A, "two 8-bit ports"); check(isacyc == i + 3, "in two ISA cycles");
        // ---- timer
        iob(16'h43, 8'h34); iob(16'h40, 8'h00); iob(16'h40, 8'h10); state(0); pass(3000);  iob(16'h43, 8'h00); iib(16'h40); c1 = q; iib(16'h40); w1 = {q, c1}; t0 = $time; pass(50000);  iob(16'h43, 8'h00); iib(16'h40); c1 = q; iib(16'h40); w2 = {q, c1};
        i = ($time - t0) * 1193 / 1000000; check(w1 - w2 > i - 6 && w1 - w2 < i + 6, "timer runs at 1.19 MHz");
        iob(16'h43, 8'hB6); iob(16'h42, 8'd6); iob(16'h42, 8'd0); iob(16'h61, 8'h03); @(posedge spk) t0 = $time; repeat (100) @(posedge spk); i = ($time - t0) / 100; check(i > 4960 && i < 5100, "speaker square wave"); iob(16'h61, 0);
        // ---- interrupt controllers
        iob(16'h20, 8'h11); iob(16'h21, 8'h08); iob(16'h21, 8'h04); iob(16'h21, 8'h01); iob(16'hA0, 8'h11); iob(16'hA1, 8'h70); iob(16'hA1, 8'h02); iob(16'hA1, 8'h01); iob(16'h21, 8'hFB); iob(16'hA1, 8'hBF);
        iib(16'h21); check(q == 8'hFB, "mask reads back"); check(~intr, "quiet"); irq[14] = 1; pass(6000); check(intr, "IRQ14"); inta; check(vector == 8'h76, "vector 76"); iob(16'hA0, 8'h20); iob(16'h20, 8'h20); #100 check(~intr, "taken"); irq[14] = 0; pass(6000); 
        iob(16'h21, 8'hF0); irq[3] = 1; pass(6000); check(intr, "IRQ3"); irq[3] = 0; pass(6000); check(~intr, "a line that drops is forgotten");
        zreg(13'h1FFB, 8'hF9); pass(3000); check(intr, "Amiga raises IRQ3"); inta; check(vector == 8'h0B, "vector 0B"); iob(16'h20, 8'h0B); iib(16'h20); check(q == 8'h08, "in service"); iob(16'h20, 8'h20);
        // timer at the same time as IRQ3: the timer goes first
        irq[3] = 1; iob(16'h43, 8'h34); iob(16'h40, 8'd50); iob(16'h40, 0); pass(60000);  inta; check(vector == 8'h08, "timer first"); check(~intr, "lower priority waits"); iob(16'h20, 8'h20); #100 check(intr, "then IRQ3"); inta; check(vector == 8'h0B, "IRQ3 second"); iob(16'h20, 8'h20); irq[3] = 0; iob(16'h21, 8'hFB);
        // ---- FERR# is IRQ13
        iob(16'hA1, 8'hDF); pass(9000); check(~intr, "no FPU error"); ferr_n = 0; pass(6000); check(intr, "FERR# interrupts"); inta; check(vector == 8'h75, "vector 75"); ferr_n = 1; iob(16'hA0, 8'h20); iob(16'h20, 8'h20); pass(6000); check(~intr, "FERR# cleared"); iob(16'hA1, 8'hBF); iob(16'h21, 8'hFD);
        // ---- keyboard from the Amiga
        iob(16'h64, 8'hAA); pass(1000); iib(16'h60); check(q == 8'h55, "controller self-test"); iob(16'h64, 8'hAE); pass(45000);  zcyc(Z + 24'h7FFF1, 1, 0, 1, 0);
        zreg(13'h1FFF, 8'h1E); pass(3000); check(intr, "keyboard interrupt"); inta; check(vector == 8'h09, "vector 09"); iib(16'h60); check(q == 8'h1E, "scan code"); iob(16'h20, 8'h20); pass(2000); check(int2, "INT2 to the Amiga"); zcyc(Z + 24'h7FFF1, 1, 0, 1, 0); check(zv[4], "key taken event"); #300 check(~int2, "reading clears it");
        // ---- CMOS clock
        iob(16'h70, 8'h09); iib(16'h71); check(q == 8'h26, "year in BCD"); iob(16'h70, 8'h45); iob(16'h71, 8'hC3); iob(16'h70, 8'h46); iob(16'h71, 8'h11); iob(16'h70, 8'h45); iib(16'h71); check(q == 8'hC3, "CMOS byte");
        // ---- NMI from IOCHCK#
        iob(16'h70, 8'h0F); irq[0] = 0; pass(6000); check(nmi, "IOCHCK gives NMI"); irq[0] = 1; pass(6000);  iob(16'h70, 8'h8F);
        // ---- DMA channel 2, bytes, device to memory at an odd address, while the 486 keeps running
        iob(16'h0C, 0); iob(16'h0B, 8'h46); iob(16'h04, 8'h01); iob(16'h04, 8'h30); iob(16'h81, 8'h05); iob(16'h05, 8'd12); iob(16'h05, 0); mw32(32'h53000, 32'hEEEEEEEE); mw32(32'h5300C, 32'hEEEEEEEE); fill(32'h53008); check(cval, "line cached before the DMA"); neads = 0; ninv = 0; iob(16'h0A, 8'h02);
        arm(2, 13, 1); i = 0; ok = 1; while (dleft > 0 && i < 6000) begin i = i + 1; mw32(32'h6000 + 4*(i & 63), i); mr32(32'h6000 + 4*(i & 63)); if (v !== i) ok = 0; if (i % 7 == 0) begin bus(0, 1, 0, 32'h334, 4'b0011, 0); if (v[15:0] !== 16'hBEEF) ok = 0; end end
        repeat (400) state(0); check(ok, "486 unharmed by DMA"); check(neads == 13 && ninv == 1 && !cval, "DMA writes drop the cached line"); check(dleft == 0, "13 bytes asked for"); check(tcs == 1, "one terminal count");
        s = 16'h1234; for (i = 0; i < 13; i = i + 1) begin mr32(32'h53000 + ((i + 1) & ~3)); pat = v >> (8 * ((i + 1) & 3)); check(pat == s[7:0], "DMA byte"); s = s * 5 + 16'h1357; end
        // the same with nothing but ISA ports and writes to the shared memory, a clock later each time: a request of DMA's must fall on every clock of such a cycle, and neither may wait for the other
        ok = 1; for (k1 = 0; k1 < 24; k1 = k1 + 1) begin iob(16'h0C, 0); iob(16'h0B, 8'h46); iob(16'h04, 8'h01); iob(16'h04, 8'h31); iob(16'h81, 8'h05); iob(16'h05, 8'd12); iob(16'h05, 0); iob(16'h0A, 8'h02); arm(2, 13, 1); repeat (k1) state(0); i = 0;
            while (dleft > 0 && i < 3000 && ok) begin i = i + 1; if (i % 3 == 2) bus(1, 1, 1, 32'hD6000 + 4*(i & 63), 15, i); else begin bus(0, 1, 0, 32'h334, 4'b0011, 0); if (v[15:0] !== 16'hBEEF) ok = 0; end repeat ((i * 7 + k1) % 5) state(0); end if (dleft != 0) ok = 0; repeat (60) state(0); end
        check(ok, "ISA ports and DMA at the same moment");
        mr32(32'h53000); check(v[7:0] == 8'hEE, "nothing before it"); mr32(32'h5300C); check(v[31:16] == 16'hEEEE, "nothing after it"); iib(16'h08); check(q[2], "status shows channel 2 done"); iib(16'h08); check(~q[2], "and clears"); iib(16'h05); c1 = q; iib(16'h05); check({q, c1} == 16'hFFFF, "count has run out"); iib(16'h0F); check(q[2], "channel masked again");
        // ---- channel 5, words
        iob(16'hD8, 0); iob(16'hD6, 8'h45); iob(16'hC4, 8'h80); iob(16'hC4, 8'h28); iob(16'h8B, 8'h04); iob(16'hC6, 8'd9); iob(16'hC6, 0); iob(16'hD4, 8'h01); arm(5, 10, 1); i = 0; while (dleft > 0 && i < 9000) begin state(0); i = i + 1; end repeat (300) state(0);
        check(dleft == 0 && tcs == 1, "10 words and terminal count"); s = 16'h1234; for (i = 0; i < 10; i = i + 1) begin mr32(32'h45100 + ((2*i) & ~3)); check((v >> (16 * (i & 1))) % 65536 == s, "DMA word"); s = s * 5 + 16'h1357; end
        // ---- channel 1, memory to device, auto-initialise: runs round its buffer twice
        for (i = 0; i < 4; i = i + 1) mw32(32'h70100 + 4*i, 32'h03020100 + 32'h04040404 * i);
        iob(16'h0C, 0); iob(16'h0B, 8'h59); iob(16'h02, 8'h02); iob(16'h02, 8'h01); iob(16'h83, 8'h07); iob(16'h03, 8'd7); iob(16'h03, 0); iob(16'h0A, 8'h01); fill(32'h70100); neads = 0; arm(1, 16, 0); i = 0; while (dleft > 0 && i < 9000) begin state(0); i = i + 1; end repeat (300) state(0);
        check(ngot == 16, "16 bytes to the card"); check(neads == 0 && cval, "DMA reads leave the cache alone"); for (i = 0; i < 16; i = i + 1) check(got[i][7:0] == 2 + (i & 7), "DMA out byte"); check(tcs == 2, "terminal count each time round"); iob(16'h0A, 8'h05);
        // ---- channel 1 again, addresses counting down, with interrupts acknowledged meanwhile
        iob(16'h0C, 0); iob(16'h0B, 8'h69); iob(16'h02, 8'h09); iob(16'h02, 8'h01); iob(16'h83, 8'h07); iob(16'h03, 8'd7); iob(16'h03, 0); iob(16'h0A, 8'h01); arm(1, 8, 0); i = 0; gap = 0; igap = 20; while (dleft > 0 && i < 3000) begin inta; i = i + 1; end igap = 4; repeat (300) state(0);
        check(ngot == 8 && tcs == 1, "8 bytes to the card, counting down"); for (i = 0; i < 8; i = i + 1) check(got[i][7:0] == 9 - i, "DMA counting down"); check(~gap, "BOFF# not between two INTAs"); iob(16'h0A, 8'h05);
        // ---- the line cache: every bit of the tag, then 4000 cycles at random over 16 lines with four addresses each, and DMA into the same lines
        lcsame("so far");
        for (i = 14; i < 25; i = i + 1) if (i < 23 || (32'd1 << i) < BANKS * 32'h800000) begin for (j = 0; j < 4; j = j + 1) begin mw32(32'h3A40 + 4*j, 32'h5A000000 + i*16 + j); mw32((32'h3A40 | (32'd1 << i)) + 4*j, 32'hA5000000 + i*16 + j); end
            lcrd(32'h3A44, i != 14); lcrd(32'h3A48, 1); lcrd(32'h3A4C | (32'd1 << i), 0); lcrd(32'h3A40 | (32'd1 << i), 1); lcrd(32'h3A48, 0); end
        for (j = 0; j < 4; j = j + 1) for (i = 0; i < 64; i = i + 1) mw32(lcad(j, i / 4, i % 4), 32'h01010101 * i + 32'h11223344 * j);
        for (i = 0; i < 16; i = i + 1) begin lct[i] = i & 3; lcrd(lcad(i & 3, i, i >> 2), 0); lcrd(lcad(i & 3, i, 3), 1); end
        for (k1 = 0; k1 < 4000; k1 = k1 + 1) begin lci = $random & 15; lcj = ($random & 7) < 5 ? lct[lci] : $random & 3; if (lcj < 0) lcj = 0; lck = $random & 3; lca = lcad(lcj, lci, lck); i = lct[lci] == lcj;
            case ($random & 7)
            0, 1: begin lcrd(lca, i); lct[lci] = lcj; end
            2, 3, 4: begin bus(1, 1, 1, lca, 1 + ($unsigned($random) % 15), $random); check(waits == wr_wait, "a write's clocks"); end
            5: begin mr32(lca); check(v === b.ram[lca[24:2]] && waits == one_wait, "line cache: a single read"); end        // neither uses nor fills it
            6: begin two(lca); check(v0 === b.ram[lca[24:2]] && v === b.ram[lca[24:2] ^ 1], "line cache: two words in one cycle"); if (!i) lct[lci] = -1; end        // half a line is no line
            7: repeat ($random & 7) state(0);
            endcase end
        pass(300); lcsame("after 4000 cycles"); check(lcn >= 32, "line cache in use");
        iob(16'h0C, 0); iob(16'h0B, 8'h46); iob(16'h04, 8'h01); iob(16'h04, 8'h30); iob(16'h81, 8'h05); iob(16'h05, 8'd61); iob(16'h05, 0); for (i = 0; i < 16; i = i + 1) fill(lcad(0, i, 0)); lcrd(lcad(0, 0, 0), 1); iob(16'h0A, 8'h02); arm(2, 62, 1);
        i = 0; k1 = 0; while (dleft > 0 && i < 40000) begin i = i + 1; lcrd(lcad(($random & 7) == 0, $random & 7, $random & 3), 2); if (clocks == lclk(1)) k1 = k1 + 1; if (($random & 3) == 0) bus(1, 1, 1, lcad(0, $random & 7, $random & 3), 1 + ($unsigned($random) % 15), $random); end
        repeat (100) state(0); check(dleft == 0, "line cache: DMA done"); check(k1 > 100 && k1 < i, "line cache: hits and misses while DMA writes"); for (i = 0; i < 32; i = i + 1) lcrd(lcad(0, i & 7, 0), 2); lcsame("after DMA"); iob(16'h0A, 8'h06);
        // ---- both processors take one lock, 300 times each, at every distance between their cycles
        for (k1 = 0; k1 < 2; k1 = k1 + 1) begin lkad = k1 ? 24'h05300 : 24'h00300; owner = 0; both = 0; wins1 = 0; wins2 = 0;                  // where Janus has its locks, and in the area that is copied
        zc(Z + lkad, 0, 1, 0, 0);
        zfin = 0; fork begin for (i = 0; i < 300; i = i + 1) begin ztas(Z + lkad, g1); if (g1) begin if (owner != 0) both = both + 1; owner = owner | 1; wins1 = wins1 + 1; #(50 + 13 * (i % 37)); owner = owner & 2; zcyc(Z + lkad, 0, 1, 0, 0); end #(7 * (i % 53)); end zfin = 1; end
             begin             for (j = 0; j < 300; j = j + 1) begin xchg((32'hD0000 + lkad), g2); if (g2) begin if (owner != 0) both = both + 1; owner = owner | 2; wins2 = wins2 + 1; pass(60 + 11 * (j % 29)); owner = owner & 1; bus(1, 1, 1, (32'hD0000 + lkad), 1, 0); end pass(1 + 9 * (j % 31)); end while (~zfin) pass(50); end join
        check(both == 0, "one owner at a time"); check(wins1 > 9 && wins2 > 9, "and both get their turn"); mr32((32'hD0000 + lkad)); check(v[7:0] == 0, "a lock given back is free"); if (both != 0 || wins1 < 10 || wins2 < 10 || v[7:0] != 0) $display("  lock: Amiga %0d, 486 %0d times, both at once %0d times", wins1, wins2, both);
        end
        // ---- the CPU FPGA's copy of the shared memory: quick, and never older than what the PC may already know
        check(b.u_cpu.cp_ok, "the copy is in use"); copies("the copy is complete");
        zc(Z + 24'h05000, 0, 1, 1, 16'h1234); pass(400); mr32(32'hD5000); check(v[15:0] == 16'h3412 && waits < 8, "read from the copy, quickly");
        ok = 1; for (i = 1; i < 16; i = i + 1) begin mw32(32'hD5010, 32'h11223344); bus(1, 1, 1, 32'hD5010, i, 32'hAABBCCDD); mr32(32'hD5010); x = 32'h11223344; for (j = 0; j < 4; j = j + 1) if (i[j]) x[8*j +: 8] = 32'hAABBCCDD >> (8*j); if (v !== x) ok = 0; end check(ok, "own writes read back at once, byte lanes");
        w1 = $time; for (i = 0; i < 100; i = i + 1) bus(1, 1, 1, 32'hD8000 + 2*i, i[0] ? 12 : 3, {2{16'h4000 + i[15:0]}}); w1 = ($time - w1) / 100; w2 = $time; ok = 1; for (i = 0; i < 100; i = i + 1) begin bus(1, 1, 0, 32'hD8000 + 2*i, i[0] ? 12 : 3, 0); if (v[16*(i & 1) +: 16] !== 16'h4000 + i[15:0]) ok = 0; end w2 = ($time - w2) / 100; check(ok, "100 words"); $display("  shared memory, a word: %0d ns to write, %0d ns to read", w1, w2);
        if (VGA != 1) begin for (i = 0; i < 4; i = i + 1) mw32(32'hD5020 + 4*i, 32'h71000000 + i); pass(3000); ok = 1; for (i = 0; i < 4; i = i + 1) begin two(32'hD5020 + 4*i); if (v0 !== 32'h71000000 + i || v !== 32'h71000000 + (i ^ 1)) ok = 0; end check(ok, "two words in one cycle");
            mw32(32'hD0340, 32'h72000001); mw32(32'hD0344, 32'h72000002); two(32'hD0340); check(v0 === 32'h72000001 && v === 32'h72000002, "and from the area that is not copied"); end
        // XCHG in the copied area: the answer must not come before the word it has left behind
        ok = 1; for (i = 0; i < 24; i = i + 1) begin mw32(32'hD5300, 32'h01010101 * i); mw32(32'hD5304, i); if (i[0]) pass(20 * i); lk_ <= #TX 1'bx; lk_ <= #TA 0; bus(1, 1, 0, 32'hD5300, 1, 0); if (v[7:0] !== i[7:0]) ok = 0;
            lk_ <= #TX 1'bx; lk_ <= #TA 1; bus(1, 1, 0, 32'hD5300, 1, 0); if (v[7:0] !== 8'hFF) ok = 0; lk_ <= #TX 1'bx; lk_ <= #TA 0; bus(1, 1, 1, 32'hD5300, 1, 32'h40 + i); lk_ <= #TX 1'bx; lk_ <= #TA 1; bus(1, 1, 0, 32'hD5300, 1, 0); if (v[7:0] !== 8'h40 + i) ok = 0; end check(ok, "a locked pair in the copied area");
        // a byte lane each, both at once, all over the same 16 words
        for (i = 0; i < 8; i = i + 1) mw32(32'hD5100 + 4*i, 0); pass(2000);
        zfin = 0; fork begin for (i = 0; i < 300; i = i + 1) begin ze[i % 16] = i * 7; zcyc(Z + 24'h05100 + 2*(i % 16), 0, 0, 1, {8'h00, ze[i % 16]}); #(3 * (i % 41)); end zfin = 1; end
             begin nstale = 0; for (j = 0; j < 900; j = j + 1) begin pe[j % 16] = j * 5; bus(1, 1, 1, 32'hD5100 + 2*(j % 16), j[0] ? 4 : 1, {4{pe[j % 16]}}); if (j % 5 == 0) begin bus(1, 1, 0, 32'hD5100 + 2*(j % 16), 15, 0); if (v[16*(j & 1) +: 8] !== pe[j % 16]) nstale = nstale + 1; end pass(j % 23); end while (~zfin) pass(50); end join
        check(nstale == 0, "the 486 always sees its own last write"); pass(3000); ok = 1; for (i = 0; i < 16; i = i + 1) begin zc(Z + 24'h05100 + 2*i, 1, 1, 1, 0); bus(1, 1, 0, 32'hD5100 + 2*i, 15, 0); if (zv !== {v[16*(i & 1) +: 8], v[16*(i & 1) + 8 +: 8]} || zv !== {pe[i], ze[i]}) ok = 0; end check(ok, "both sides agree on what both wrote");
        // the same words from both sides: whoever comes last, both must see the same
        zfin = 0; fork begin for (i = 0; i < 300; i = i + 1) begin zcyc(Z + 24'h05200 + 2*(i % 5), 0, i % 3 != 1, i % 3 != 2, 16'hA000 + i); #(5 * (i % 29)); end zfin = 1; end begin for (j = 0; j < 1200; j = j + 1) begin bus(1, 1, 1, 32'hD5200 + 2*(j % 5), (j % 5) & 1 ? 12 : 3, {2{16'h5000 + j[15:0]}}); pass(j % 17); end while (~zfin) pass(50); end join
        pass(3000); copies("one order of writes for both");
        // each word of the Amiga's once only, while the PC writes elsewhere without a break: one that is not said shows at the end
        zfin = 0; fork begin for (i = 0; i < 700; i = i + 1) begin zcyc(Z + 24'h07000 + 2*i, 0, 1, 1, 16'hC000 + i); #(i % 23); end zfin = 1; end begin j = 0; while (~zfin) begin bus(1, 1, 1, 32'hD8000 + 4*(j % 512), 15, 32'h60000000 + j); j = j + 1; end end join
        pass(3000); copies("no write of the Amiga is forgotten while the PC writes");
        // data, then a flag: in the copy, in the area that is not copied, and as an interrupt
        nstale = 0; n3l = n3; fork for (i = 1; i <= 100; i = i + 1) begin for (k1 = 0; k1 < 4; k1 = k1 + 1) zcyc(Z + 24'h06000 + 2*k1, 0, 1, 1, 16'h0101 * i[7:0] + k1); zcyc(i[0] ? Z + 24'h06100 : Z + 24'h00320, 0, 1, 0, {i[7:0], 8'h00}); if (i % 3 == 0) zreg(13'h1FFB, 8'hF9); while (pcseen != i) #20; end
             for (j = 1; j <= 100; j = j + 1) begin if (j % 3 == 0) begin while (n3 == n3l) state(0); n3l = n3; end v = 0; while (v[7:0] !== j[7:0]) bus(1, 1, 0, j[0] ? 32'hD6100 : 32'hD0320, 1, 0); bus(1, 1, 0, 32'hD6004, 15, 0); if (v !== {j[7:0] + 8'd3, j[7:0], j[7:0] + 8'd2, j[7:0]}) nstale = nstale + 1; pcseen = j; end join
        check(nstale == 0, "data are there before the flag, to the PC");
        nstale = 0; fork for (j = 1; j <= 60; j = j + 1) begin for (k2 = 0; k2 < 4; k2 = k2 + 1) mw32(32'hD6200 + 4*k2, 32'h01010101 * j + k2); bus(1, 1, 1, j[0] ? 32'hD6300 : 32'hD0330, 1, j); while (amseen != j) pass(50); end
             for (i = 1; i <= 60; i = i + 1) begin zv = 0; while (zv[15:8] !== i[7:0]) zcyc(i[0] ? Z + 24'h06300 : Z + 24'h00330, 1, 1, 0, 0); zcyc(Z + 24'h0620C, 1, 1, 1, 0); if (zv !== {i[7:0] + 8'd3, i[7:0]}) nstale = nstale + 1; amseen = i; end join
        check(nstale == 0, "data are there before the flag, to the Amiga");
        // "after you": each says that it wants in, then looks at the other. That both see nothing must never happen
        nstale = 0; nold = 0; for (i = 0; i < 400; i = i + 1) begin mw32(32'hD6400, 0); mw32(32'hD6480, 0); pass(1500); zfin = 0;
            fork begin zcyc(Z + 24'h06400, 0, 1, 0, 16'h0100); zcyc(Z + 24'h06480, 1, 1, 0, 0); g1 = zv[8]; zfin = 1; end begin pass(1 + 7 * (i % 163)); bus(1, 1, 1, 32'hD6480, 1, 1); bus(1, 1, 0, 32'hD6400, 1, 0); g2 = v[0]; while (~zfin) pass(50); end join
            if (~g1 & ~g2) nstale = nstale + 1; if (g1 ^ g2) nold = nold + 1; end check(nstale == 0, "never both first"); check(nold > 50, "though often one"); 
        // said all over again while the Amiga writes just where that is going on
`ifndef LOCKSTEP                                             // it reaches into the source, where the cells beside it would not follow (gate.sh)
        for (i = 0; i < 32768; i = i + 1) b.u_cpu.u_cp.lane[0].m[i] = 8'hEE; for (i = 0; i < 32768; i = i + 1) b.u_cpu.u_cp.lane[3].m[i] = 8'hEE; b.u_cpu.hello = 1; pass(2000); check(b.u_br.all, "the bridge says it all again");
        zfin = 0; fork begin i = 0; while (b.u_br.all) begin zcyc(Z + {7'd0, b.u_br.rfa + 16'd2 + i[2:0], 1'b0}, 0, 1, 1, 16'hB000 + i); #(i % 61); i = i + 1; end zfin = 1; end while (~zfin) pass(100); join pass(3000); check(i > 500, "many times"); copies("and gets it right"); zc(Z + 24'h10000, 0, 1, 1, 16'h4107);
`endif
        if (Z3 == 1) begin : zz                                   // ---- Zorro III: 32 bits, any bytes, back to back, and cycles that are for others
            reg [31:0] m [0:15]; reg [3:0] w; reg [31:0] x; integer c, t3; for (c = 0; c < 16; c = c + 1) begin m[c] = $random; z3cyc(Z3B + 32'h8000 + 4*c, 0, 15, m[c], 0, 1); end
            fork begin for (c = 0; c < 3000; c = c + 1) begin x = $random; w = $random; if (w == 0) w = 6; zdl = $random & 63; j = $random & 15; if (c % 7 == 0) z3cyc((c & 1) ? 32'h40088000 + 4*j : 32'hC0008000 + 4*j, c & 1, 15, x, 0, 0);
                if (x[0]) begin z3cyc(Z3B + 32'h8000 + 4*j, 0, w, x, 0, 1); for (k1 = 0; k1 < 4; k1 = k1 + 1) if (w[k1]) m[j][8*k1 +: 8] = x[8*k1 +: 8]; end
                else begin z3cyc(Z3B + 32'h8000 + 4*j, 1, 15, 0, 0, 1); check(z3v === m[j], "Zorro III: 32 bits"); end if (x[1]) #(x[7:4]); end zdl = 0; zfin = 1; end
              begin zfin = 0; while (~zfin) begin mr32(32'hD8000 + 4*($random & 15)); pass($random & 255); end end join
            pass(3000); for (c = 0; c < 16; c = c + 1) begin mr32(32'hD8000 + 4*c); check(v === {m[c][7:0], m[c][15:8], m[c][23:16], m[c][31:24]}, "and the PC sees the same"); end
            zfin = 0; fork begin t3 = $time; for (c = 0; c < 500; c = c + 1) z3cyc(Z3B + 32'h8000, 1, 15, 0, 0, 1); $display("  Zorro III: a read of 32 bits every %0d ns, a write every", ($time - t3) / 500); t3 = $time; for (c = 0; c < 500; c = c + 1) z3cyc(Z3B + 32'h8000, 0, 15, c, 0, 1); $display("  %0d ns", ($time - t3) / 500); zfin = 1; end while (~zfin) pass(100); join
        end
        // ---- a Zorro write whose strobes come with /AS
        fork for (i = 0; i < 4; i = i + 1) begin zfast(Z + 24'h11000 + 2*i, 16'h5AC3 + 16'h1111 * i); #100; zcyc(Z + 24'h11000 + 2*i, 1, 1, 1, 0); check(zv == 16'h5AC3 + 16'h1111 * i, "Zorro write with early strobes"); end pass(10000); join
        // ---- IOCHRDY stretches a cycle; the Amiga reads shared memory at the same time
        chrdy = 0; fork begin bus(0, 1, 0, 32'h336, 4'b0100, 0); w1 = waits; end begin #4000 chrdy = 1; end begin for (j = 0; j < 6; j = j + 1) begin zcyc(Z + 24'h10000, 1, 1, 1, 0); check(zv == 16'h4107, "Amiga not held up by the PC"); end end join check(v[23:16] == 8'h5A && w1 > 60, "IOCHRDY waits");
        if (VGA != 0) begin                                       // ---- VGA: planes, latches, both directions, with DMA in between
            iob(16'h3C2, 8'h63); vr3(16'h3C4, 4, 8'h06); vr3(16'h3C4, 2, 8'h0F); vr3(16'h3CE, 6, 8'h05); vr3(16'h3CE, 5, 8'h00); vr3(16'h3CE, 8, 8'hFF); vr3(16'h3CE, 0, 0); vr3(16'h3CE, 1, 0); vr3(16'h3CE, 3, 0); vr3(16'h3CE, 7, 15);
            iob(16'h3CE, 8); iib(16'h3CF); check(q == 8'hFF, "a register reads back"); iob(16'h3C8, 5); iob(16'h3C9, 8'h11); iob(16'h3C9, 8'h22); iob(16'h3C9, 8'h33);
            for (i = 0; i < 4; i = i + 1) begin vr3(16'h3C4, 2, 1 << i); for (j = 0; j < 16; j = j + 1) mw32(32'hA0000 + 4*j, 32'h01010101 * (16*i + j)); end
            vr3(16'h3C4, 2, 8'h0F); mr32(32'hA0008); vr3(16'h3CE, 8, 8'h0F); bus(1, 1, 1, 32'hA0040, 4'b0010, 32'h0000FF00); vr3(16'h3CE, 8, 8'hFF);   // latches, bit mask
            for (i = 0; i < 4; i = i + 1) begin vr3(16'h3CE, 4, i); mr32(32'hA0014); check(v == 32'h01010101 * (16*i + 5), "video memory by plane"); mr32(32'hA0040); check(v[15:8] == ((16*i + 2) | 15), "latch and bit mask"); end
            check(vw_(18'h14) === 32'h35251505, "planes side by side in SRAM");
            iob(16'h0C, 0); iob(16'h0B, 8'h46); iob(16'h04, 8'h00); iob(16'h04, 8'h32); iob(16'h81, 8'h05); iob(16'h05, 8'd15); iob(16'h05, 0); iob(16'h0A, 8'h02); arm(2, 16, 1); i = 0; ok = 1;
            while (dleft > 0 && i < 6000) begin mw32(32'hA0080 + 4*(i & 7), 32'h01010101 * (i & 255)); mr32(32'h6000); mr32(32'hA0080 + 4*(i & 7)); if (v !== 32'h01010101 * (i & 255)) ok = 0; i = i + 1; end repeat (400) state(0);
            check(ok && dleft == 0, "video memory while DMA runs"); s = 16'h1234; for (i = 0; i < 16; i = i + 1) begin mr32(32'h53200 + (i & ~3)); pat = v >> (8 * (i & 3)); check(pat == s[7:0], "and the DMA's data"); s = s * 5 + 16'h1357; end
            // ---- a long queue, a read behind it, and DMA that must not wait for either: the read is broken off and its answer kept
            iob(16'h0C, 0); iob(16'h0B, 8'h46); iob(16'h04, 8'h00); iob(16'h04, 8'h34); iob(16'h81, 8'h05); iob(16'h05, 8'd15); iob(16'h05, 0); iob(16'h0A, 8'h02); w1 = nagain; ok = 1;
            for (j = 0; j < 8; j = j + 1) begin for (i = 0; i < 480; i = i + 1) mw32(32'hA4000 + 4*i, i + 7*j); if (j == 1) arm(2, 16, 1); vr3(16'h3CE, 4, j & 3); mr32(32'hA4000 + 4*479); if (v !== 479 + 7*j) ok = 0; mr32(32'hA4000 + 4*3); if (v !== 3 + 7*j) ok = 0; end i = 0; while (dleft > 0 && i < 6000) begin state(0); i = i + 1; end repeat (400) state(0);
            check(ok, "reads broken off by DMA give the right answer"); check(dleft == 0, "DMA past a full queue"); check(nagain > w1, "cycles were taken back");
            // ---- 256 colours: writes without wait states, reads from the copy
            vr3(16'h3C4, 4, 8'h0E); vr3(16'h3CE, 5, 8'h40); pass(20000 * 45); ok = 1; for (i = 0; i < 64; i = i + 1) begin mw32(32'hA0000 + 4*i, 32'h04030201 * i ^ 32'h3C00A55A); if (waits != one_wait && nagain == w1) ok = 0; w1 = nagain; end check(ok, "256 colours: writes without wait states");
            j = 0; ok = 1; for (i = 0; i < 64; i = i + 1) begin mr32(32'hA0000 + 4*i); if (v !== (32'h04030201 * i ^ 32'h3C00A55A)) ok = 0; if (filled) ok = 0; if (waits > 4) j = j + 1; end check(ok, "256 colours: read back, not cached"); check(j < 16, "256 colours: reads from the copy");
            bus(1, 1, 1, 32'hA0004, 4'b0100, 32'h00770000); mr32(32'hA0004); check(v === ((32'h04030201 ^ 32'h3C00A55A) & 32'hFF00FFFF | 32'h00770000), "a byte into the copy");
            bus(1, 1, 1, 32'hA0800, 4'b0010, 32'h00006600); mr32(32'hA0800); vr_ = v; check(v[15:8] === 8'h66 && v === vw_(18'h800), "a byte that the copy did not have"); mr32(32'hA0800); check(v === vr_, "nor makes one up"); bus(1, 1, 1, 32'hA0900, 4'b1000, 32'h55000000); mr32(32'hA0900); check(v === vw_(18'h900) && v[31:24] === 8'h55, "nor from the byte with the valid bit");
            vr3(16'h3C4, 2, 8'h05); mw32(32'hA0008, 32'hEEDDCCBB); mr32(32'hA0008); check(v === ((32'h04030201 * 2 ^ 32'h3C00A55A) & 32'hFF00FF00 | 32'h00DD00BB), "plane mask in the copy"); vr3(16'h3C4, 2, 8'h0F);
            vr3(16'h3C4, 4, 8'h06); vr3(16'h3CE, 5, 8'h00); mw32(32'hA0000, 32'h5A5A5A5A); vr3(16'h3C4, 4, 8'h0E); vr3(16'h3CE, 5, 8'h40); ok = 1; for (i = 0; i < 4; i = i + 1) begin mr32(32'hA0000 + 4*i); if (v !== (i == 0 ? 32'h5A5A5A5A : vw_(4*i))) ok = 0; end check(ok, "a planar write behind the copy's back");
            // ---- VESA: the memory is cleared, banks, the window at E0000000, lines when asked for
            for (i = 1; i < 6; i = i + 1) begin iow_(16'h1CE, (i == 5) ? 4 : i); dvw(i == 1 ? 640 : i == 2 ? 480 : i == 3 ? 8 : i == 4 ? 0 : 16'h41); end
            pass(11000000); mw32(32'hE0012340, 32'h44332211); mr32(32'hE0012340); check(v === 32'h44332211, "the window at E0000000"); pass(1000); check(vw_(18'h12340 / 4) === 32'h44332211, "and where it leads"); mr32(32'hE0022340); check(v === 0, "another bank, cleared"); mr32(32'hE0012340); check(v === 32'h44332211, "back again");
            iow_(16'h1CE, 4); dvw(16'h01); iow_(16'h1CE, 5); dvw(1); mr32(32'hA2340); check(v === 32'h44332211, "the same through a bank"); dvw(2); mr32(32'hA2340); check(v === 0, "and the next"); bus(1, 1, 1, 32'hA2340, 4'b0001, 32'h99); dvw(1); mr32(32'hA2340); check(v === 32'h44332211, "banks kept apart in the copy"); dvw(2); mr32(32'hA2340); check(v === 32'h99, "and a byte in one");
            dvw(0); for (i = 0; i < 320; i = i + 1) begin j = 4*i; mw32(32'hA0000 + j, {j[7:2], 2'd3, j[7:2], 2'd2, j[7:2], 2'd1, j[7:2], 2'd0}); end pass(20000);
            p_lreq = ~p_lreq; #60 p_lreq = ~p_lreq; i = ndot; dots = 0; pass(30000); ok = (ndot - i == 640); for (j = 0; j < 640; j = j + 1) if (fb[j] !== j[7:0]) ok = 0; check(ok, "a line as the Pico asks"); p_lreq = ~p_lreq; i = ndot; dots = 0; pass(30000); ok = (ndot - i == 640); for (j = 0; j < 640; j = j + 1) if (fb[j] !== ((j + 640) & 255)) ok = 0; check(ok, "and the next one"); p_lreq = ~p_lreq; #60 p_lreq = ~p_lreq; dots = 0; pass(30000); ok = (dots == 640); for (j = 0; j < 640; j = j + 1) if (fb[j] !== j[7:0]) ok = 0; check(ok, "and a new picture from the top");
            iow_(16'h1CE, 4); dvw(0); check(pcol[5] === {6'h11, 6'h22, 6'h33}, "the Pico has the palette"); check(vbad == 0 && nhead > 0, "clean control bytes");
            // ---- how fast
            vr3(16'h3C4, 4, 8'h06); vr3(16'h3CE, 5, 8'h00); for (i = 1; i < 5; i = i * 2) begin vrate(1, i, 32'hA4000, "planar"); mr32(32'hA0000); end for (i = 1; i < 5; i = i * 2) vrate(0, i, 32'hA4000, "planar");
            vr3(16'h3C4, 4, 8'h0E); vr3(16'h3CE, 5, 8'h40); pass(20000 * 45); for (i = 1; i < 5; i = i * 2) begin vrate(1, i, 32'hA4000, "256 colours"); mr32(32'hA0000); end for (i = 1; i < 5; i = i * 2) vrate(0, i, 32'hA4000, "256 colours"); for (i = 1; i < 5; i = i * 2) vrate(0, i, 32'hA8000, "256, not in copy");
            // the queue: registers that change behind a waiting write, reads that overtake it
            vr3(16'h3C4, 4, 8'h06); vr3(16'h3CE, 5, 8'h00); for (i = 0; i < 1000; i = i + 1) mw32(32'hA1000 + 4*i, i); for (i = 0; i < 1000; i = i + 1) bus(1, 1, 1, 32'hA2000 + (i & ~3), 4'd1 << (i & 3), {4{i[7:0]}});
            ok = 1; for (j = 0; j < 4; j = j + 1) begin vr3(16'h3CE, 4, j); for (i = 0; i < 1000; i = i + 97) begin mr32(32'hA1000 + 4*i); if (v !== i) ok = 0; end for (i = 0; i < 1000; i = i + 44) begin mr32(32'hA2000 + i); if (v[7:0] !== i[7:0] || v[31:24] !== i[7:0] + 8'd3) ok = 0; end end check(ok, "planar writes read back in all planes");
            for (i = 0; i < 40; i = i + 1) begin vr3(16'h3C4, 2, 1 << (i & 3)); bus(1, 1, 1, 32'hA3000, 4'b0001, i + 1); if (i[2]) begin vr3(16'h3CE, 4, i & 3); mr32(32'hA3000); if (v[7:0] !== i + 1) ok = 0; end end check(ok, "a read waits for the queue, map mask as it was");
            check(vw_(18'h3000) === 32'h28272625, "each plane its last value"); vr3(16'h3C4, 2, 8'h0F);
            for (i = 0; i < 20; i = i + 1) begin vr3(16'h3C4, 4, 8'h06); vr3(16'h3CE, 5, 0); for (j = 0; j <= i; j = j + 1) mw32(32'hA3400 + 16*j, 32'h11111111 * (i & 7)); vr3(16'h3C4, 4, 8'h0E); mw32(32'hA3400, 32'hCAFE0000 + i); mr32(32'hA3400); if (v !== 32'hCAFE0000 + i) ok = 0; vr3(16'h3C4, 4, 8'h06); mr32(32'hA3400 + 16*i); if (i != 0 && v !== 32'h11111111 * (i & 7)) ok = 0; end check(ok, "planar and 256-colour writes stay in order");
        end else begin iob(16'h3C4, 2); i = isacyc; bus(1, 1, 0, 32'hA0000, 15, 0); check(isacyc > i, "VGA off: A0000 is on the ISA bus"); end
        // ---- halt, then a reset through the keyboard controller; memory survives
        mw32(32'h700, 32'h52455345); bus(0, 0, 1, 0, 4'b0100, 0); check(waits < 8, "halt is acknowledged"); bus(0, 0, 1, 0, 4'b0010, 0); pass(1000); check(~rst, "nor does a flush reset"); iob(16'h64, 8'hFE); i = 0; while (!rst && i < 2000) begin state(0); i = i + 1; end check(rst, "keyboard controller resets the 486"); i = 0; while (rst) begin edge1; i = i + 1; end check(i >= 80, "reset long enough"); repeat (5) state(0);
        mr32(32'h700); check(v == 32'h52455345, "RAM survives it"); iib(16'h21); check(q == 8'hFD, "chipset keeps its settings");
        // ---- the Amiga resets the PC: everything starts again
        fork zreg(13'h1FFD, 8'hFA); pass(30000); join check(rst, "Amiga resets the PC"); zcyc(Z + 24'h7FFF5, 1, 0, 1, 0); while (rst) edge1; repeat (5) state(0); bus(1, 0, 0, 32'hFFFFFFF0, 15, 0); check(v == {b.flash[4+1011], b.flash[4+1010], b.flash[4+1009], b.flash[4+1008]}, "starts again"); iib(16'h21); check(q == 8'hFF, "chipset reset");   // the 486 answers BOFF# meanwhile
        copies("the copy is right to the end");
        // ---- the Amiga itself is reset: its memory is cleared, and so must the copy be
        zc(Z + 24'h05400, 0, 1, 1, 16'hBEEF); i = ngood; fork begin #500 zr = 0; #20000 zr = 1; end pass(60000); join check(~b.u_cpu.cp_ok, "the copy is not used after a reset of the Amiga"); check(rst, "nor does the PC run");
        if (Z3 == 1) begin zc(24'hE80048, 0, 1, 0, 16'h0000); zc(24'hE80044, 0, 1, 1, 16'h4000); end else begin zc(24'hE8004A, 0, 1, 1, 16'h0000); zc(24'hE80048, 0, 1, 1, 16'h2000); end while (~b.u_cpu.cp_ok && $realtime < 115000000) pass(10000); check(ngood == i + 1, "until it has been said again"); zc(Z + 24'h05400, 1, 1, 1, 0); check(zv === 0, "shared memory cleared"); copies("the copy too");
        check(fights == 0, "never two drivers on one wire"); if (fights != 0) $display("fights %b", fights);
        pass(300); lcsame("at the end");
        if (bad == 0) $display("PASS at %0s MHz: %0d checks (%0d 486 cycles, %0d ISA cycles, %0d DMA transfers)", speed == 0 ? "25" : speed == 2 ? "40" : speed == 3 ? "33 (a clock more)" : "33", checks, ncyc, isacyc, dmacyc); else $display("FAILED: %0d of %0d", bad, checks);
        $finish;
    end
    initial begin #120000000 $display("FAIL: ran out of time"); $finish; end
endmodule
`default_nettype wire
