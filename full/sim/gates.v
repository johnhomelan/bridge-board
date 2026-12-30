// Lattice's memory block and clock parts, for simulating the synthesised logic (gate.sh). The rest comes with Yosys.
// Only what this card uses: 1, 4, 9 and 18 bit widths, no output registers.
`timescale 1ns/1ps
`default_nettype none
module DP16KD (
    input wire DIA0,DIA1,DIA2,DIA3,DIA4,DIA5,DIA6,DIA7,DIA8,DIA9,DIA10,DIA11,DIA12,DIA13,DIA14,DIA15,DIA16,DIA17,
    input wire ADA0,ADA1,ADA2,ADA3,ADA4,ADA5,ADA6,ADA7,ADA8,ADA9,ADA10,ADA11,ADA12,ADA13, CEA,OCEA,CLKA,WEA,RSTA,CSA0,CSA1,CSA2,
    input wire DIB0,DIB1,DIB2,DIB3,DIB4,DIB5,DIB6,DIB7,DIB8,DIB9,DIB10,DIB11,DIB12,DIB13,DIB14,DIB15,DIB16,DIB17,
    input wire ADB0,ADB1,ADB2,ADB3,ADB4,ADB5,ADB6,ADB7,ADB8,ADB9,ADB10,ADB11,ADB12,ADB13, CEB,OCEB,CLKB,WEB,RSTB,CSB0,CSB1,CSB2,
    output wire DOA0,DOA1,DOA2,DOA3,DOA4,DOA5,DOA6,DOA7,DOA8,DOA9,DOA10,DOA11,DOA12,DOA13,DOA14,DOA15,DOA16,DOA17,
    output wire DOB0,DOB1,DOB2,DOB3,DOB4,DOB5,DOB6,DOB7,DOB8,DOB9,DOB10,DOB11,DOB12,DOB13,DOB14,DOB15,DOB16,DOB17);
    parameter DATA_WIDTH_A = 18, DATA_WIDTH_B = 18, REGMODE_A = "NOREG", REGMODE_B = "NOREG", RESETMODE = "SYNC", ASYNC_RESET_RELEASE = "SYNC",
        WRITEMODE_A = "NORMAL", WRITEMODE_B = "NORMAL", CSDECODE_A = "0b000", CSDECODE_B = "0b000", GSR = "ENABLED", CLKAMUX = "CLKA", CLKBMUX = "CLKB", INIT_DATA = "STATIC";
    reg [17:0] m [0:1023]; reg [17:0] qa, qb; integer i; initial begin for (i = 0; i < 1024; i = i + 1) m[i] = 0; qa = 0; qb = 0; end
    wire [13:0] aa = {ADA13,ADA12,ADA11,ADA10,ADA9,ADA8,ADA7,ADA6,ADA5,ADA4,ADA3,ADA2,ADA1,ADA0}, ab = {ADB13,ADB12,ADB11,ADB10,ADB9,ADB8,ADB7,ADB6,ADB5,ADB4,ADB3,ADB2,ADB1,ADB0};
    wire [17:0] da = {DIA17,DIA16,DIA15,DIA14,DIA13,DIA12,DIA11,DIA10,DIA9,DIA8,DIA7,DIA6,DIA5,DIA4,DIA3,DIA2,DIA1,DIA0};
    wire [17:0] db = {DIB17,DIB16,DIB15,DIB14,DIB13,DIB12,DIB11,DIB10,DIB9,DIB8,DIB7,DIB6,DIB5,DIB4,DIB3,DIB2,DIB1,DIB0};
    // bit k of the narrow widths lives in data bits 0-7 and 9-16 of the 18; the ninth bits are not reached
    function [4:0] pos(input [3:0] k); pos = k[3] ? 5'd9 + k[2:0] : {2'b0, k[2:0]}; endfunction
    function [17:0] rd(input [17:0] w, input integer width, input [3:0] lo); case (width) 9: rd = {9'd0, lo[3] ? w[17:9] : w[8:0]}; 1: rd = w[pos(lo)]; 4: rd = {w[pos({lo[3:2],2'd3})],w[pos({lo[3:2],2'd2})],w[pos({lo[3:2],2'd1})],w[pos({lo[3:2],2'd0})]}; default: rd = w; endcase endfunction
    wire ena = CEA & ({CSA2,CSA1,CSA0} == 0), enb = CEB & ({CSB2,CSB1,CSB0} == 0);
    always @(posedge CLKA) if (ena) begin
        if (~WEA | WRITEMODE_A == "READBEFOREWRITE") qa <= rd(m[aa[13:4]], DATA_WIDTH_A, aa[3:0]);
        if (WEA) case (DATA_WIDTH_A) 9: if (aa[3]) m[aa[13:4]][17:9] <= da[8:0]; else m[aa[13:4]][8:0] <= da[8:0]; 1: m[aa[13:4]][pos(aa[3:0])] <= da[0];
            4: begin m[aa[13:4]][pos({aa[3:2],2'd0})] <= da[0]; m[aa[13:4]][pos({aa[3:2],2'd1})] <= da[1]; m[aa[13:4]][pos({aa[3:2],2'd2})] <= da[2]; m[aa[13:4]][pos({aa[3:2],2'd3})] <= da[3]; end
            default: begin if (aa[0]) m[aa[13:4]][8:0] <= da[8:0]; if (aa[1]) m[aa[13:4]][17:9] <= da[17:9]; end endcase
    end
    always @(posedge CLKB) if (enb) begin
        if (~WEB | WRITEMODE_B == "READBEFOREWRITE") qb <= rd(m[ab[13:4]], DATA_WIDTH_B, ab[3:0]);
        if (WEB) case (DATA_WIDTH_B) 9: if (ab[3]) m[ab[13:4]][17:9] <= db[8:0]; else m[ab[13:4]][8:0] <= db[8:0]; 1: m[ab[13:4]][pos(ab[3:0])] <= db[0];
            4: begin m[ab[13:4]][pos({ab[3:2],2'd0})] <= db[0]; m[ab[13:4]][pos({ab[3:2],2'd1})] <= db[1]; m[ab[13:4]][pos({ab[3:2],2'd2})] <= db[2]; m[ab[13:4]][pos({ab[3:2],2'd3})] <= db[3]; end
            default: begin if (ab[0]) m[ab[13:4]][8:0] <= db[8:0]; if (ab[1]) m[ab[13:4]][17:9] <= db[17:9]; end endcase
    end
    assign {DOA17,DOA16,DOA15,DOA14,DOA13,DOA12,DOA11,DOA10,DOA9,DOA8,DOA7,DOA6,DOA5,DOA4,DOA3,DOA2,DOA1,DOA0} = qa;
    assign {DOB17,DOB16,DOB15,DOB14,DOB13,DOB12,DOB11,DOB10,DOB9,DOB8,DOB7,DOB6,DOB5,DOB4,DOB3,DOB2,DOB1,DOB0} = qb;
    initial if (REGMODE_A != "NOREG" || REGMODE_B != "NOREG" || !(DATA_WIDTH_A == 1 || DATA_WIDTH_A == 4 || DATA_WIDTH_A == 9 || DATA_WIDTH_A == 18)) $display("FAIL: this memory set-up is not modelled");
endmodule
// 800 MHz oscillator locked to the 50 MHz input: each output divides it, CPHASE is its delay in steps of 1.25 ns
module EHXPLLL (input wire CLKI, CLKFB, PHASESEL1, PHASESEL0, PHASEDIR, PHASESTEP, PHASELOADREG, STDBY, PLLWAKESYNC, RST, ENCLKOP, ENCLKOS, ENCLKOS2, ENCLKOS3,
    output wire CLKOP, CLKOS, CLKOS2, CLKOS3, LOCK, INTLOCK, REFCLK, CLKINTFB);
    parameter CLKI_DIV = 1, CLKFB_DIV = 1, CLKOP_DIV = 8, CLKOS_DIV = 8, CLKOS2_DIV = 8, CLKOS3_DIV = 8, CLKOP_CPHASE = 0, CLKOS_CPHASE = 0, CLKOS2_CPHASE = 0, CLKOS3_CPHASE = 0,
        CLKOP_FPHASE = 0, CLKOS_FPHASE = 0, CLKOS2_FPHASE = 0, CLKOS3_FPHASE = 0, FEEDBK_PATH = "", CLKOP_ENABLE = "", CLKOS_ENABLE = "", CLKOS2_ENABLE = "", CLKOS3_ENABLE = "",
        OUTDIVIDER_MUXA = "", OUTDIVIDER_MUXB = "", OUTDIVIDER_MUXC = "", OUTDIVIDER_MUXD = "", PLLRST_ENA = "", INTFB_WAKE = "", STDBY_ENABLE = "", DPHASE_SOURCE = "",
        PLL_LOCK_MODE = 0, CLKOP_TRIM_POL = "", CLKOP_TRIM_DELAY = 0, CLKOS_TRIM_POL = "", CLKOS_TRIM_DELAY = 0;
    reg [3:0] q = 0; reg go = 0; initial @(posedge CLKI) go = 1;
    `define OUT(k, D, C) initial begin wait (go); #(1.25 * (C - (D - 1))); forever begin q[k] = 1; #(1.25 * D / 2); q[k] = 0; #(1.25 * D / 2); end end
    `OUT(0, CLKOP_DIV, CLKOP_CPHASE) `OUT(1, CLKOS_DIV, CLKOS_CPHASE) `OUT(2, CLKOS2_DIV, CLKOS2_CPHASE) `OUT(3, CLKOS3_DIV, CLKOS3_CPHASE)
    assign {CLKOS3, CLKOS2, CLKOS, CLKOP} = q; assign LOCK = go, INTLOCK = go, REFCLK = CLKI, CLKINTFB = q[0];
endmodule
// The MachXO2's memory block, only as Yosys uses it here: 512 x 18, one port written, the other read
module DP8KC (
    input wire DIA0,DIA1,DIA2,DIA3,DIA4,DIA5,DIA6,DIA7,DIA8, ADA0,ADA1,ADA2,ADA3,ADA4,ADA5,ADA6,ADA7,ADA8,ADA9,ADA10,ADA11,ADA12, CEA,OCEA,CLKA,WEA,CSA0,CSA1,CSA2,RSTA,
    input wire DIB0,DIB1,DIB2,DIB3,DIB4,DIB5,DIB6,DIB7,DIB8, ADB0,ADB1,ADB2,ADB3,ADB4,ADB5,ADB6,ADB7,ADB8,ADB9,ADB10,ADB11,ADB12, CEB,OCEB,CLKB,WEB,CSB0,CSB1,CSB2,RSTB,
    output wire DOA0,DOA1,DOA2,DOA3,DOA4,DOA5,DOA6,DOA7,DOA8, DOB0,DOB1,DOB2,DOB3,DOB4,DOB5,DOB6,DOB7,DOB8);
    parameter DATA_WIDTH_A = 9, DATA_WIDTH_B = 9, REGMODE_A = "NOREG", REGMODE_B = "NOREG", CSDECODE_A = "0b000", CSDECODE_B = "0b000", WRITEMODE_A = "NORMAL", WRITEMODE_B = "NORMAL",
        GSR = "ENABLED", RESETMODE = "SYNC", ASYNC_RESET_RELEASE = "SYNC", INIT_DATA = "STATIC";
    reg [17:0] m [0:511]; reg [17:0] q; integer i;
    initial begin for (i = 0; i < 512; i = i + 1) m[i] = 0; q = 0; if (DATA_WIDTH_A != 18 || DATA_WIDTH_B != 18 || REGMODE_B != "NOREG") $display("FAIL: this memory set-up is not modelled"); end
    wire [8:0] aa = {ADA12,ADA11,ADA10,ADA9,ADA8,ADA7,ADA6,ADA5,ADA4}, ab = {ADB12,ADB11,ADB10,ADB9,ADB8,ADB7,ADB6,ADB5,ADB4};
    always @(posedge CLKA) if (CEA & WEA) begin if (ADA0) m[aa][8:0] <= {DIA8,DIA7,DIA6,DIA5,DIA4,DIA3,DIA2,DIA1,DIA0}; if (ADA1) m[aa][17:9] <= {DIB8,DIB7,DIB6,DIB5,DIB4,DIB3,DIB2,DIB1,DIB0}; end
    always @(posedge CLKB) if (CEB) q <= m[ab];
    assign {DOB8,DOB7,DOB6,DOB5,DOB4,DOB3,DOB2,DOB1,DOB0,DOA8,DOA7,DOA6,DOA5,DOA4,DOA3,DOA2,DOA1,DOA0} = q;
endmodule
module \$_TBUF_ (input wire A, E, output wire Y); assign Y = E ? A : 1'bz; endmodule
module DCCA (input wire CLKI, CE, output wire CLKO); assign CLKO = CLKI & CE; endmodule
module USRMCLK (input wire USRMCLKI, USRMCLKTS); endmodule
`default_nettype wire
