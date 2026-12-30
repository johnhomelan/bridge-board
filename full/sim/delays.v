// Chip and track delays for the test bench (-DDELAYS, see timing.sh). A signal is unknown (X) from its first possible change until it has settled,
// so whatever reads it too early, or does not get it held long enough, goes wrong visibly.
// Two corners each for the CPU and bridge FPGAs (+fpga=), the video and Zorro FPGAs (+xo=) and for the 486's buffers, SRAM and tracks (+rest=): 0 slow, 1 fast.
`timescale 1ns/1ps
`default_nettype none
// T0, T1: first change and settled, slow corner. F0, F1: the same, fast corner.
module dly #(parameter W = 1, parameter FPGA = 0, parameter real T0 = 0, T1 = 0, F0 = 0, F1 = 0) (input wire [W-1:0] i, output wire [W-1:0] o);
    integer c; real a, b;
    initial begin c = 0; if (FPGA == 2) begin if (!$value$plusargs("xo=%d", c)) c = 0; end else if (FPGA) begin if (!$value$plusargs("fpga=%d", c)) c = 0; end else if (!$value$plusargs("rest=%d", c)) c = 0; a = c ? F0 : T0; b = c ? F1 : T1; end
    genvar g; generate for (g = 0; g < W; g = g + 1) begin : b_
        reg q, k = 0, e = 0; realtime t = -100; assign o[g] = q; initial begin #0 q = i[g]; end
        always @(i[g]) begin t = $realtime; if (b - a > 0.05) q <= #(a) 1'bx; e = ~e; k <= #(b) e; end      // k: b ns after each change
        always @(k) if ($realtime - t > b - 0.002) q <= i[g];
    end endgenerate
endmodule
// One FPGA pin whose edges differ: rising slow, fast; falling slow, fast.
module pin2 #(parameter real US = 0, UF = 0, DS = 0, DF = 0) (input wire i, output wire o);
    integer c; real u, d; reg q = 1; assign o = q; initial begin if (!$value$plusargs("fpga=%d", c)) c = 0; u = c ? UF : US; d = c ? DF : DS; end
    always @(posedge i) q <= #(u) 1; always @(negedge i) q <= #(d) 0;
endmodule
// A driver that is switched on and off: on after EN at the latest, off after DIS; in between it may do either.
module swt #(parameter W = 1, parameter real EN = 0, DIS = 0, ENF = 0, DISF = 0) (input wire [W-1:0] d, input wire en, output wire [W-1:0] o);
    integer c; real a, b; initial begin if (!$value$plusargs("rest=%d", c)) c = 0; a = c ? ENF : EN; b = c ? DISF : DIS; end
    reg [1:0] s = 0; reg k = 0, h = 0, e = 0; realtime t = -100;    // s: 0 off, 1 changing, 2 on
    always @(en) begin t = $realtime; e = ~e; if (en === 1'b1) begin h <= #(a / 4) e; k <= #(a) e; end else begin h <= #(b / 4) e; k <= #(b) e; end end
    always @(h) if (en === 1'b1 ? s != 2 : s != 0) s = 1;
    always @(k) if ($realtime - t > ((en === 1'b1) ? a : b) - 0.002) s = (en === 1'b1) ? 2 : 0;
    initial #300 s = (en === 1'b1) ? 2 : 0;                  // settled after switch-on, whatever happened at time 0
    assign o = (s == 2) ? d : (s == 1) ? {W{1'bx}} : {W{1'bz}};
endmodule
// Two IS61WV204816BLL-10 side by side, data sheet rev. A: tAA 10, tOHA 2.5, tDOE 6, tHZOE 5, tPWE 8, tAW 8, tSD 6, tSA = tHA = tHD = 0.
module sram_t #(parameter BANKS = 1) (input wire [24:2] a, input wire [3:0] be_n, input wire oe_n, we_n, input wire [31:0] di, output wire [31:0] do_, input wire [31:0] mem,
    output reg wr, output reg [22:0] wa, output reg [31:0] wd, output reg [3:0] wbe);
    integer bad = 0; realtime ta = 0, td = 0, tf = 0; reg run = 0, ok = 0, kx = 0, ko = 0, e = 0, on = 0; initial begin wr = 0; #1000 on = 1; end
    wire fit = ({1'b0, a[24:23]} < BANKS);
    task no(input [8*44-1:0] w, input real x); begin bad = bad + 1; if (bad < 12) $display("FAIL SRAM: %0s (%0.1f ns) at %0t", w, x, $realtime); end endtask
    always @(a) begin ta = $realtime; e = ~e; kx <= #2.5 e; ko <= #10 e; if (run & on) no("address moves while WE# is low", $realtime - tf); end
    always @(be_n) if (run & on) no("byte select moves while WE# is low", $realtime - tf);
    always @(kx) if ($realtime - ta < 9.99 || $realtime < 20) ok = 0;
    always @(ko) if ($realtime - ta > 9.99) ok = 1;
    always @(di) td = $realtime;
    swt #(32, 6.0, 5.0, 2.0, 1.5) t (.d(ok ? mem : 32'bx), .en(~oe_n & we_n & fit), .o(do_));
    always @(we_n) if (we_n === 1'b0) begin run = 1; tf = $realtime; if (on && ^{a, be_n} === 1'bx) no("WE# falls, address unsettled", 0); end
        else if (we_n === 1'b1 && run) begin run = 0;
            if (on) begin if ($realtime - tf < 7.99) no("WE# too short", $realtime - tf); if ($realtime - ta < 7.99) no("address late for the write", $realtime - ta); end
            wa = a; wbe = ~be_n; wd = di; if ($realtime - td < 5.99) begin wd = 32'bx; if (on) no("data late for the write", $realtime - td); end
            if (fit) begin wr = 1; wr <= #0.01 0; end end
endmodule
// The video SRAM, IS61WV51216BLL-10: tAA 10, tOHA 2.5, tDOE 6.5, tHZOE 4, tPWE 8, tAW 8, tSD 6, tSA = tHA = tHD = 0.
module sram16_t (input wire [18:0] a, input wire [1:0] be_n, input wire oe_n, we_n, input wire [15:0] di, output wire [15:0] do_, input wire [15:0] mem, output reg wr, output reg [18:0] wa, output reg [15:0] wd, output reg [1:0] wbe);
    integer bad = 0; realtime ta = 0, td = 0, tf = 0; reg run = 0, ok = 0, kx = 0, ko = 0, e = 0, on = 0; initial begin wr = 0; #6000 on = 1; end
    task no(input [8*44-1:0] w, input real x); begin bad = bad + 1; if (bad < 12) $display("FAIL video SRAM: %0s (%0.1f ns) at %0t", w, x, $realtime); end endtask
    always @(a) begin ta = $realtime; e = ~e; kx <= #2.5 e; ko <= #10 e; if (run & on) no("address moves while WE# is low", $realtime - tf); end
    always @(be_n) if (run & on) no("byte select moves while WE# is low", $realtime - tf);
    always @(kx) if ($realtime - ta < 9.99 || $realtime < 20) ok = 0;
    always @(ko) if ($realtime - ta > 9.99) ok = 1;
    reg [15:0] mq; always @(mem) mq <= #2.51 mem;                // what it gave stays for tOHA
    always @(di) td = $realtime;
    swt #(16, 6.5, 4.0, 2.0, 1.5) t (.d(ok ? mq : 16'bx), .en(~oe_n & we_n), .o(do_));
    always @(we_n) if (we_n === 1'b0) begin run = 1; tf = $realtime; if (on && ^{a, be_n} === 1'bx) no("WE# falls, address unsettled", 0); end
        else if (we_n === 1'b1 && run) begin run = 0;
            if (on) begin if ($realtime - tf < 7.99) no("WE# too short", $realtime - tf); if ($realtime - ta < 7.99) no("address late for the write", $realtime - ta); end
            wa = a; wbe = ~be_n; wd = di; if ($realtime - td < 5.99) begin wd = 16'bx; if (on) no("data late for the write", $realtime - td); end
            wr = 1; wr <= #0.01 0; end
endmodule
`default_nettype wire
