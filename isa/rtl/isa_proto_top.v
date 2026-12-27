// Zorro II + ISA test card, no 386: the Janus board and the ISA bridge behind one Zorro connector.
`default_nettype none
module isa_proto_top #(parameter RESET_CLKS = 50000) (
    input  wire        clk50,
    input  wire        z_rst_n, z_as_n, z_uds_n, z_lds_n, z_read, z_doe, z_cfgin_n,
    input  wire [23:1] z_a,
    inout  wire [15:0] z_d,
    output wire        z_dbuf_oe_n, z_dbuf_dir, z_slave_n, z_cfgout_n,
    output wire        int2_drive, xrdy_drive,             // high turns on an open-drain driver
    output wire        led_configured, led_isa,
    inout  wire [15:0] isa_ad,
    output wire        isa_le_hi, isa_le_lo, isa_dbuf_oe_n, isa_dbuf_dir,
    output wire        isa_bclk, isa_bale, isa_memr_n, isa_memw_n, isa_smemr_n, isa_smemw_n, isa_ior_n, isa_iow_n,
    output wire        isa_refresh_n, isa_resetdrv,
    input  wire        isa_iochrdy, isa_memcs16_n, isa_iocs16_n,
    output wire        irq_ld_n, irq_clk, input wire irq_d
);
    wire [15:0] d1, d2, ad_out, pc_q; wire oe1, oe2, sl1, sl2, co1, i1, i2, ad_oe, kbd_stb;
    wire u0,u1,u2,u3,u4,u5,u6,u7; wire [7:0] k, m; wire [1:0] f;
    wire doe = oe1 | oe2;
    assign z_d = doe ? (oe2 ? d2 : d1) : 16'hzzzz;
    // /SLAVE is due 35 ns after /AS; the address arrives earlier. Keep /AS out of everything but the last gate.
    wire se1, se2; (* keep *) wire any_sel = se1 | se2;
    assign z_slave_n = ~(any_sel & ~z_as_n);
    assign z_dbuf_dir = doe;
    assign z_dbuf_oe_n = z_slave_n | (z_read & ~doe);
    assign int2_drive = i1 | i2;
    assign led_configured = ~z_cfgout_n;
    assign isa_ad = ad_oe ? ad_out : 16'hzzzz;
    reg [21:0] blink = 0;                                  // stretch ISA activity to about 80 ms
    always @(posedge clk50) blink <= ~(isa_ior_n & isa_iow_n & isa_memw_n) ? 22'h3FFFFF : blink - (blink != 0);
    assign led_isa = blink != 0;

    z2_janus u_j (.io_space(1'b0), .clk(clk50), .z_rst_n(z_rst_n), .z_as_n(z_as_n), .z_uds_n(z_uds_n), .z_lds_n(z_lds_n),
        .z_read(z_read), .z_doe(z_doe), .z_cfgin_n(z_cfgin_n), .z_a(z_a), .z_d_in(z_d), .z_d_out(d1), .z_d_oe(oe1),
        .z_slave_n(sl1), .z_sel(se1), .z_cfgout_n(co1), .z_int2(i1), .pc_we(2'b00), .pc_addr(16'h0000), .pc_d(16'h0000), .pc_q(pc_q),
        .pc_evt({3'b000, kbd_stb, 4'b0000}), .pc_ready(u0), .pc_reset(u1), .irq3_req(u2), .irq7_req(u3),
        .kbd_stb(kbd_stb), .kbd_data(k), .mode(m), .buf_at_a0000(u4), .default_mda(u5), .speaker_on(u6), .drive_to_pc(u7), .flipper(f));
    z2_isa #(.RESET_CLKS(RESET_CLKS)) u_i (.clk(clk50), .z_rst_n(z_rst_n), .z_as_n(z_as_n), .z_uds_n(z_uds_n), .z_lds_n(z_lds_n),
        .z_read(z_read), .z_doe(z_doe), .z_cfgin_n(co1), .z_a(z_a), .z_d_in(z_d), .z_d_out(d2), .z_d_oe(oe2),
        .z_slave_n(sl2), .z_sel(se2), .z_cfgout_n(z_cfgout_n), .z_int2(i2), .z_wait(xrdy_drive),
        .ad_in(isa_ad), .ad_out(ad_out), .ad_oe(ad_oe), .le_hi(isa_le_hi), .le_lo(isa_le_lo),
        .dbuf_oe_n(isa_dbuf_oe_n), .dbuf_to_isa(isa_dbuf_dir), .bclk(isa_bclk), .bale(isa_bale),
        .memr_n(isa_memr_n), .memw_n(isa_memw_n), .smemr_n(isa_smemr_n), .smemw_n(isa_smemw_n), .ior_n(isa_ior_n), .iow_n(isa_iow_n),
        .refresh_n(isa_refresh_n), .resetdrv(isa_resetdrv), .iochrdy(isa_iochrdy), .memcs16_n(isa_memcs16_n), .iocs16_n(isa_iocs16_n),
        .sh_ld_n(irq_ld_n), .sh_clk(irq_clk), .sh_d(irq_d));
endmodule
`default_nettype wire
