// Zorro-only prototype card: no 386 fitted. 50 MHz oscillator.
// With no PC present, each keyboard write is acknowledged with status bit 4,
// so interrupts can be tested from the Amiga alone.
`default_nettype none
module proto_top (
    input  wire        clk50,
    input  wire        z_rst_n, z_as_n, z_uds_n, z_lds_n, z_read, z_doe, z_cfgin_n,
    input  wire [23:1] z_a,
    inout  wire [15:0] z_d,
    output wire        z_dbuf_oe_n,  // 74LVC16245A /OE, pull up on the board
    output wire        z_dbuf_dir,   // high: card to Amiga
    output wire        z_slave_n, z_cfgout_n,
    output wire        int2_drive,   // high turns on the open-drain /INT2 driver
    output wire        led_configured, led_pc_running
);
    wire [15:0] dout, pc_q;
    wire doe, pc_reset, kbd_stb, pc_ready;
    wire irq3, irq7, bufa, mda, spk, drv;
    wire [7:0] kbd, mode;
    wire [1:0] flip;

    assign z_d         = doe ? dout : 16'hzzzz;
    assign z_dbuf_dir  = doe;
    assign z_dbuf_oe_n = z_slave_n | (z_read & ~doe);
    assign led_configured = ~z_cfgout_n;
    assign led_pc_running = ~pc_reset;

    z2_janus u (.io_space(1'b0), .clk(clk50), .z_rst_n(z_rst_n), .z_as_n(z_as_n), .z_uds_n(z_uds_n),
        .z_lds_n(z_lds_n), .z_read(z_read), .z_doe(z_doe), .z_cfgin_n(z_cfgin_n),
        .z_a(z_a), .z_d_in(z_d), .z_d_out(dout), .z_d_oe(doe), .z_slave_n(z_slave_n),
        .z_cfgout_n(z_cfgout_n), .z_int2(int2_drive),
        .pc_we(2'b00), .pc_addr(16'h0000), .pc_d(16'h0000), .pc_q(pc_q),
        .pc_evt({3'b000, kbd_stb, 4'b0000}), .pc_ready(pc_ready), .pc_reset(pc_reset),
        .irq3_req(irq3), .irq7_req(irq7), .kbd_stb(kbd_stb), .kbd_data(kbd), .mode(mode),
        .buf_at_a0000(bufa), .default_mda(mda), .speaker_on(spk), .drive_to_pc(drv),
        .flipper(flip));
endmodule
`default_nettype wire
