// The video FPGA as it goes into the chip: fpga_video and the PLL that makes its second clock, a quarter later.
// 50 MHz x 8 = 400 MHz inside; the second output starts two of those periods after the first.
`default_nettype none
module fpga_video_top (
    input  wire        clk50, hclk, v_sel, h_wr, h_mio, output wire v_ok, input wire [19:2] la, input wire [3:0] lbe_n, inout wire [31:0] ld,
    output wire [18:0] s_a, inout wire [15:0] s_d, output wire s_we_n, s_oe_n, output wire [1:0] s_be_n,
    output wire [7:0]  p_d, output wire p_ctl, p_clk, input wire p_lreq
);
    wire mclk, cclk;
    (* FREQUENCY_PIN_CLKI = "50", FREQUENCY_PIN_CLKOP = "50", FREQUENCY_PIN_CLKOS = "50", ICP_CURRENT = "9", LPF_RESISTOR = "8" *)
    EHXPLLJ #(.CLKI_DIV(1), .CLKFB_DIV(1), .CLKOP_DIV(8), .CLKOS_DIV(8), .CLKOP_CPHASE(7), .CLKOS_CPHASE(9), .CLKOP_FPHASE(0), .CLKOS_FPHASE(0), .CLKOP_ENABLE("ENABLED"), .CLKOS_ENABLE("ENABLED"),
        .FEEDBK_PATH("CLKOP"), .CLKOP_TRIM_POL("RISING"), .CLKOP_TRIM_DELAY(0), .CLKOS_TRIM_POL("RISING"), .CLKOS_TRIM_DELAY(0), .PLLRST_ENA("DISABLED"), .DPHASE_SOURCE("DISABLED"))
        u_pll (.CLKI(clk50), .CLKFB(mclk), .CLKOP(mclk), .CLKOS(cclk), .RST(1'b0), .STDBY(1'b0), .PHASESEL0(1'b0), .PHASESEL1(1'b0), .PHASEDIR(1'b0), .PHASESTEP(1'b0), .LOADREG(1'b0), .PLLWAKESYNC(1'b0), .ENCLKOP(1'b0), .ENCLKOS(1'b0));
    fpga_video u (.clk50(mclk), .cclk(cclk), .hclk(hclk), .v_sel(v_sel), .h_wr(h_wr), .h_mio(h_mio), .v_ok(v_ok), .la(la), .lbe_n(lbe_n), .ld(ld), .s_a(s_a), .s_d(s_d), .s_we_n(s_we_n), .s_oe_n(s_oe_n), .s_be_n(s_be_n),
        .p_d(p_d), .p_ctl(p_ctl), .p_clk(p_clk), .p_lreq(p_lreq));
endmodule
`default_nettype wire
