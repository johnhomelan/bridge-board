// Clocks of the CPU FPGA. The board clock is always 50 MHz. The 486's bus clock, and with it the bus
// controller, runs at the speed the jumpers ask for:
//
//   speed  bus        fitted jumpers    for example
//   0      25 MHz     none              any chip, slowly; DX4-75
//   1      33.3 MHz   A                 DX2-66, DX4-100
//   2      40 MHz     B                 DX2-80, DX4-120
//   3      33.3 MHz   A and B           as A, with the extra clock for each word that 40 MHz has: if A is not reliable
//
// The multiplier is the 486's own (CLKMUL pin). cpu leads cclk, so that after the pin and the track
// the 486 sees each edge about 4 ns before the FPGA's registers do.
`default_nettype none
module clocks (input wire clk50, input wire [1:0] speed, output wire cclk, cpu);
`ifdef SYNTHESIS
    // 800 MHz VCO; divide by 32, 24, 20. One step of CPHASE is 1.25 ns; cpu is 4 steps early, the rest comes from the routes: tools/pintimes.py adds it up
    wire a50, a25, a33, a40, b50, b25, b33, b40;
    `define PLL_FIXED .PLLRST_ENA("DISABLED"), .INTFB_WAKE("DISABLED"), .STDBY_ENABLE("DISABLED"), .DPHASE_SOURCE("DISABLED"), \
        .OUTDIVIDER_MUXA("DIVA"), .OUTDIVIDER_MUXB("DIVB"), .OUTDIVIDER_MUXC("DIVC"), .OUTDIVIDER_MUXD("DIVD"), \
        .CLKI_DIV(1), .CLKFB_DIV(1), .FEEDBK_PATH("CLKOP"), .CLKOP_ENABLE("ENABLED"), .CLKOP_DIV(16), .CLKOP_CPHASE(15), .CLKOP_FPHASE(0), \
        .CLKOS_ENABLE("ENABLED"), .CLKOS_FPHASE(0), .CLKOS2_ENABLE("ENABLED"), .CLKOS2_FPHASE(0), .CLKOS3_ENABLE("ENABLED"), .CLKOS3_FPHASE(0), \
        .CLKOS_DIV(32), .CLKOS2_DIV(24), .CLKOS3_DIV(20)
    `define PLL_PORTS .CLKI(clk50), .RST(1'b0), .STDBY(1'b0), .PHASESEL0(1'b0), .PHASESEL1(1'b0), .PHASEDIR(1'b1), .PHASESTEP(1'b1), \
        .PHASELOADREG(1'b1), .PLLWAKESYNC(1'b0), .ENCLKOP(1'b0), .ENCLKOS(1'b0), .ENCLKOS2(1'b0), .ENCLKOS3(1'b0)
    (* ICP_CURRENT="12", LPF_RESISTOR="8", MFG_ENABLE_FILTEROPAMP="1", MFG_GMCREF_SEL="2" *)
    EHXPLLL #(`PLL_FIXED, .CLKOS_CPHASE(31), .CLKOS2_CPHASE(23), .CLKOS3_CPHASE(19))
        u_a (`PLL_PORTS, .CLKFB(a50), .CLKOP(a50), .CLKOS(a25), .CLKOS2(a33), .CLKOS3(a40));
    (* ICP_CURRENT="12", LPF_RESISTOR="8", MFG_ENABLE_FILTEROPAMP="1", MFG_GMCREF_SEL="2" *)
    EHXPLLL #(`PLL_FIXED, .CLKOS_CPHASE(31+28), .CLKOS2_CPHASE(23+20), .CLKOS3_CPHASE(19+16))
        u_b (`PLL_PORTS, .CLKFB(b50), .CLKOP(b50), .CLKOS(b25), .CLKOS2(b33), .CLKOS3(b40));
    // speed only changes while everything on cclk is held in reset
    (* keep *) wire cmux = speed[0] ? a33 : speed[1] ? a40 : a25;
    DCCA u_d (.CLKI(cmux), .CE(1'b1), .CLKO(cclk));
    assign cpu = speed[0] ? b33 : speed[1] ? b40 : b25;
`elsif VERILATOR
    assign cclk = clk50, cpu = clk50;
`else
    reg b = 0; real h;
    always @* case (speed) 0: h = 20.0; 2: h = 12.5; default: h = 15.0; endcase
    initial h = 20.0;
    real ph; initial begin if (!$value$plusargs("phase=%f", ph)) ph = 0; #(ph) forever begin #(h) b = ~b; end end      // phase: keeps its edges from falling together with clk50's (gate.sh)
    real lead; initial if (!$value$plusargs("lead=%f", lead)) lead = 2.5;
    reg c = 0; always @(b) c <= #(lead) b;
    assign cpu = b, cclk = c;                                // cpu as the 486 sees it
`endif
endmodule

// Small clock-crossing FIFO, 4 deep. The writer must look at full only if it can overrun it.
module afifo #(parameter W = 8) (
    input wire wclk, wrst, we, input wire [W-1:0] wd, output wire full,
    input wire rclk, rrst, re, output wire [W-1:0] rd, output wire empty
);
    reg [W-1:0] m [0:3]; reg [2:0] wb, wg, rb, rg, wg1, wg2, rg1, rg2;
    wire [2:0] wn = wb + 1'b1, rn = rb + 1'b1;
    initial begin wb = 0; wg = 0; rb = 0; rg = 0; wg1 = 0; wg2 = 0; rg1 = 0; rg2 = 0; end
    always @(posedge wclk) begin {rg2, rg1} <= {rg1, rg}; if (wrst) begin wb <= 0; wg <= 0; end else if (we & ~full) begin m[wb[1:0]] <= wd; wb <= wn; wg <= wn ^ (wn >> 1); end end
    always @(posedge rclk) begin {wg2, wg1} <= {wg1, wg}; if (rrst) begin rb <= 0; rg <= 0; end else if (re & ~empty) begin rb <= rn; rg <= rn ^ (rn >> 1); end end
    assign full = (wg == {~rg2[2:1], rg2[0]}), empty = (rg == wg2), rd = m[rb[1:0]];
endmodule

// PC time, whatever the CPU's speed: one-clock ticks on cclk at 1.193182 MHz and 32.768 kHz, from 50 MHz.
module timebase (input wire clk50, cclk, output wire tick_pit, tick_32k);
    reg [25:0] acc = 0; reg [31:0] pacc = 0; reg tp = 0, tr = 0; wire [32:0] pn = pacc + 32'd2814750;   // 32768 * 2^32 / 50 MHz
    always @(posedge clk50) begin
        if (acc >= 26'd50000000 - 26'd1193182) begin acc <= acc - (26'd50000000 - 26'd1193182); tp <= ~tp; end else acc <= acc + 26'd1193182;
        pacc <= pn[31:0]; if (pn[32]) tr <= ~tr;
    end
    reg [2:0] a = 0, b = 0; always @(posedge cclk) begin a <= {a[1:0], tp}; b <= {b[1:0], tr}; end
    assign tick_pit = a[2] ^ a[1], tick_32k = b[2] ^ b[1];
endmodule
`default_nettype wire
