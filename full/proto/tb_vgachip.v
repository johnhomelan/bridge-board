`timescale 1ns/1ps
module tb;
  parameter QB = 9;
  real HP = 25.0, MP = 20.0; reg hclk = 0, mclk = 0; always #(HP/2) hclk = ~hclk; always #(MP/2) mclk = ~mclk; reg rst = 1;
  reg sel = 0, io = 0, wr = 0; reg [16:0] a = 0; reg [3:0] be = 0; reg [31:0] d = 0; wire [31:0] q; wire room, done; wire [17:0] sa; wire [15:0] sdo, sdi; wire doe, we, oe; wire [1:0] sbe; wire [7:0] px; wire pv, de, hs, vs, plw; wire [7:0] pln; wire [17:0] pld;
  reg cclk = 0; always @(mclk) cclk <= #(MP/4) mclk;
  vgachip #(.QB(QB)) u(hclk, mclk, cclk, rst, sel, io, wr, a, be, d, q, room, done, sa, sdo, sdi, doe, we, oe, sbe, px, pv, de, hs, vs, plw, pln, pld);
  // The SRAM with its real times, IS61WV25616 -10: 10 ns from address to data, old data stay 2.5 ns, WE# 8 ns, address steady all the while.
  // The chip's pins: out 6.5 ns (lines differ by up to 1), in 5.5 ns; the track 0.5 ns each way
  reg [15:0] m [0:131071]; integer viol = 0;
  wire [17:0] pa; genvar g; generate for (g = 0; g < 18; g = g + 1) begin : pin assign #(6.5 + (g % 3) * 0.5) pa[g] = sa[g]; end endgenerate
  wire [15:0] pd; assign #(7.0) pd = sdo; wire [1:0] pb; assign #(6.5) pb = sbe; wire pw; assign #(7.0) pw = we & cclk; wire poe; assign #(6.5) poe = oe;
  reg [15:0] so; always @(pa or poe) begin so <= #2.5 16'hx; so <= #10 poe ? m[pa[16:0]] : 16'hx; end assign #(6.0) sdi = so;
  real tw, ta, td; initial begin tw = 0; ta = 0; td = 0; end always @(pa or pb) begin ta = $realtime; if (pw) viol = viol + 1; end always @(pd) begin td = $realtime; if (pw & $realtime > tw + 3) viol = viol + 1; end
  always @(posedge pw) begin tw = $realtime; if (tw - ta < 0) viol = viol + 1; end
  always @(negedge pw) begin if ($realtime - tw < 8 || $realtime - td < 6 || $realtime - ta < 8) viol = viol + 1; if (pb[0]) m[pa[16:0]][7:0] = pd[7:0]; if (pb[1]) m[pa[16:0]][15:8] = pd[15:8]; end
  integer T1 = 4, PT = 5; real t0;
  // the 486 with the CPU FPGA in between. Planar or not, a write is five clocks from T1 to T1 as now (four with fast); a read waits for done and takes two more
  task cyc(input i, input w, input [16:0] ad, input [3:0] b, input [31:0] dd); begin @(posedge hclk); @(posedge hclk); while (w & ~room) @(posedge hclk); #1 sel = 1; io = i; wr = w; a = ad; be = b; d = dd; @(posedge hclk); #1 sel = 0;
     if (w) begin repeat (T1 - 3) @(posedge hclk); end else begin while (~done) @(posedge hclk); repeat (2) @(posedge hclk); end end endtask
  task ob(input [15:0] p, input [7:0] v); cyc(1, 1, p, 4'd1 << p[1:0], {4{v}}); endtask
  task ow(input [15:0] p, input [7:0] n, input [7:0] v); begin ob(p, n); ob(p + 1, v); end endtask
  // reference: the planes, a byte at a time
  reg [7:0] pl [0:3][0:65535]; reg [7:0] lt [0:3]; reg [7:0] sq [0:7], gc [0:15]; integer bad = 0, checks = 0;
  task setsq(input [2:0] n, input [7:0] v); begin sq[n] = v; ow(16'h3C4, n, v); end endtask task setgc(input [3:0] n, input [7:0] v); begin gc[n] = v; ow(16'h3CE, n, v); end endtask
  function [7:0] f1(input [7:0] x, input [7:0] l); case (gc[3][4:3]) 0: f1 = x; 1: f1 = x & l; 2: f1 = x | l; default: f1 = x ^ l; endcase endfunction
  task rwb(input [16:0] ad, input [7:0] v); integer p; reg [7:0] h, r, k; begin h = ({v, v} >> gc[3][2:0]); for (p = 0; p < 4; p = p + 1) if (sq[2][p]) begin k = gc[8]; r = h; case (gc[5][1:0]) 0: if (gc[1][p]) r = {8{gc[0][p]}}; 2: r = {8{v[p]}}; 3: begin k = h & gc[8]; r = {8{gc[0][p]}}; end endcase
      if (gc[5][1:0] == 1) pl[p][ad[15:0]] = lt[p]; else pl[p][ad[15:0]] = (f1(r, lt[p]) & k) | (lt[p] & ~k); end end endtask
  task rrb(input [16:0] ad, output [7:0] v); integer p; begin for (p = 0; p < 4; p = p + 1) lt[p] = pl[p][ad[15:0]]; if (gc[5][3]) begin v = 8'hFF; for (p = 0; p < 4; p = p + 1) if (gc[7][p]) v = v & ~(lt[p] ^ {8{gc[2][p]}}); end else v = lt[gc[4][1:0]]; end endtask
  task meas(input [79:0] name, input ch, input integer t); integer sz, n; begin T1 = t; for (sz = 1; sz <= 4; sz = sz * 2) begin
      @(posedge hclk); t0 = $realtime; for (n = 0; n < 3000; n = n + 1) cyc(0, 1, (n * sz) & 17'h0FFFC, (sz == 4) ? 15 : (sz == 2) ? 3 << ((n * 2) & 2) : 1 << (n & 3), n); $write("%s %2d-bit: write %5.1f", name, sz * 8, 3000.0 * sz * 1000 / ($realtime - t0)); #20000;
      t0 = $realtime; for (n = 0; n < 1000; n = n + 1) cyc(0, 0, (n * sz) & 17'h0FFFC, (sz == 4) ? 15 : (sz == 2) ? 3 << ((n * 2) & 2) : 1 << (n & 3), 0); $display(" read %5.1f MB/s", 1000.0 * sz * 1000 / ($realtime - t0)); #20000; end end endtask
  // n writes of 32 bits in one go: how long the 486 is busy with them, and how long until all is in the memory
  task burst(input [79:0] name, input integer n); integer z; real a1, b1; begin #100000; @(posedge hclk); a1 = $realtime; for (z = 0; z < n; z = z + 1) cyc(0, 1, (z * 4) & 17'h0FFFC, 15, z); b1 = $realtime; while (u.hv | u.ob | u.hne | (u.wn != 0)) @(posedge mclk);
     $display("%s %5d writes of 32 bits: the 486 is busy %7.1f us, %5.1f MB/s; all done after %7.1f us", name, n, (b1 - a1) / 1000, n * 4000.0 / (b1 - a1), ($realtime - a1) / 1000); end endtask
  integer i, j, k, x, y; reg [7:0] v; reg [16:0] ad; reg [3:0] bb; reg [31:0] dd; integer s0; reg [7:0] shot [0:639][0:479];
  initial begin
    if (!$value$plusargs("hp=%f", HP)) ; if (!$value$plusargs("mp=%f", MP)) ; if (!$value$plusargs("pt=%d", PT)) ; for (i = 0; i < 131072; i = i + 1) m[i] = 0; for (i = 0; i < 65536; i = i + 1) for (j = 0; j < 4; j = j + 1) pl[j][i] = 0; for (i = 0; i < 4; i = i + 1) lt[i] = 0; #200 rst = 0; #200;
    // 640 x 480 x 16
    ob(16'h3C2, 8'hE3); setsq(1, 1); setsq(2, 15); setsq(3, 0); setsq(4, 6); setgc(0, 0); setgc(1, 0); setgc(2, 0); setgc(3, 0); setgc(4, 0); setgc(5, 0); setgc(6, 5); setgc(7, 15); setgc(8, 255);
    ow(16'h3D4, 17, 0); ow(16'h3D4, 0, 95); ow(16'h3D4, 1, 79); ow(16'h3D4, 4, 84); ow(16'h3D4, 6, 11); ow(16'h3D4, 7, 8'h3E); ow(16'h3D4, 8, 0); ow(16'h3D4, 9, 8'h40); ow(16'h3D4, 12, 0); ow(16'h3D4, 13, 0); ow(16'h3D4, 16, 8'hEA); ow(16'h3D4, 18, 8'hDF); ow(16'h3D4, 19, 40); ow(16'h3D4, 23, 8'hE3); ow(16'h3D4, 24, 255);
    cyc(1, 0, 16'h3D8, 4'b0100, 0); for (i = 0; i < 16; i = i + 1) begin ob(16'h3C0, i); ob(16'h3C0, i); end ob(16'h3C0, 16); ob(16'h3C0, 1); ob(16'h3C0, 18); ob(16'h3C0, 15); ob(16'h3C0, 20); ob(16'h3C0, 0); ob(16'h3C0, 32); ob(16'h3C6, 255);
    // every write mode, mask, rotate, function, against the reference; registers changed right behind writes
    s0 = 1; for (i = 0; i < 4000; i = i + 1) begin x = $random(s0); case (x[3:0]) 0: setsq(2, x[7:4]); 1: setgc(0, x[7:4]); 2: setgc(1, x[7:4]); 3: setgc(3, x[8:4]); 4: setgc(5, {4'd0, x[6] & x[7], 1'b0, x[5:4]}); 5: setgc(8, x[11:4]); 6: setgc(4, x[5:4]); 7: setgc(2, x[7:4]);
        8, 9: begin ad = {11'd0, x[9:4], 2'b00} >> 2 << 2; k = x[11:10]; cyc(0, 0, ad, 4'd1 << k, 0); rrb(ad + k, v); checks = checks + 1; if (q[8*k +: 8] !== v) begin bad = bad + 1; if (bad < 6) $display("read %h.%0d: %h, should be %h", ad, k, q[8*k +: 8], v); end end
        default: begin ad = {11'd0, x[9:4], 2'b00} >> 2 << 2; bb = x[13:10]; if (bb == 0) bb = 15; dd = $random(s0); cyc(0, 1, ad, bb, dd); for (j = 0; j < 4; j = j + 1) if (bb[j]) rwb(ad + j, dd[8*j +: 8]); end endcase end
    #20000; for (i = 0; i < 256; i = i + 1) for (j = 0; j < 4; j = j + 1) begin checks = checks + 1; if (m[2*i + (j >> 1)][8*(j & 1) +: 8] !== pl[j][i]) bad = bad + 1; end $display("planar logic: %0d checks, %0d wrong", checks, bad);
    setgc(0, 0); setgc(1, 0); setgc(3, 0); setgc(5, 0); setgc(8, 255); setsq(2, 15); setgc(4, 0);
    meas("planar", 0, PT); T1 = PT; burst("planar", 100); burst("planar", 500); burst("planar", 1000); burst("planar", 9600);
    // a picture, and what comes out in screen order
    for (i = 0; i < 131072; i = i + 1) m[i] = (i * 16'h9E37) ^ (i >> 3); @(posedge vs); @(negedge vs); x = 0; y = 0; y = 0; bad = 0; checks = 0; 
    fork begin : shot_ reg od; od = 0; while (y < 480) begin @(posedge mclk); if (pv) begin if (de) begin k = y * 80 + x / 8; v = {4'd0, m[2*k+1][15 - (x & 7)], m[2*k+1][7 - (x & 7)], m[2*k][15 - (x & 7)], m[2*k][7 - (x & 7)]}; checks = checks + 1; if (px !== v) begin bad = bad + 1; if (bad < 4) $display("dot %0d,%0d: %h, should be %h", x, y, px, v); end x = x + 1; end if (od & ~de) begin if (x != 640) bad = bad + 1; x = 0; y = y + 1; end od = de; end end end
         begin while (y < 480) begin cyc(0, 1, 17'h0C000 + ((y * 4) & 17'hFFC), 15, y); end end join $display("640 x 480 picture while the 486 writes flat out: %0d dots, %0d wrong", checks, bad);
    // 320 x 200 x 256
    setsq(4, 14); setgc(5, 8'h40); setsq(1, 1); ow(16'h3D4, 0, 95); ow(16'h3D4, 1, 79); ow(16'h3D4, 9, 8'h41); ow(16'h3D4, 20, 8'h40); #100000; meas("chain-4", 1, 3); burst("chain-4", 16000); $display("SRAM timing broken %0d times", viol); $finish; end
  initial begin #120000000 $display("time out vc %0d hc %0d vt %0d vd %0d vs %0d y %0d x %0d de %b act %b", u.vc, u.hc, u.vt, u.vd, u.vs, y, x, de, u.act); $finish; end
endmodule
