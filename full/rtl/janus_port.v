// The Amiga's view of the bridgeboard, in the bridge FPGA: shared RAM, Janus registers, windows. The bus itself is the Zorro FPGA's (fpga_zorro.v, which has
// the list of what the wires between them say). Same clock on both.
//
// 512 kB window, A18-A17 choose the view:
//   00 byte   Amiga byte n = PC byte n
//   01 word   byte lanes swapped, so 68000 words match x86 words
//   10 gfx    read-only, splits CGA 2-bit pixels into two bitplanes
//   11 I/O    only 1E000-1FFFF decodes here, and only here
// Inside each 128 kB view:
//   00000 buffer 64K | 10000 colour 32K | 18000 parameter 16K | 1C000 mono 8K | 1E000 I/O 8K
`default_nettype none
module janus_port (
    input  wire        clk, zs, zrst, zbusy, input wire [5:0] zc, inout wire [15:0] zx,
    output wire        z_int2,                                // active high, for an open-drain driver
    // PC side, synchronous to clk. Read data arrives one clock after the address.
    input  wire [1:0]  pc_we, input wire [16:1] pc_addr, input wire [15:0] pc_d, output wire [15:0] pc_q, input wire [7:0] pc_evt,
    output wire        pc_ready,                              // low while RAM is being cleared after reset
    output wire        pc_reset, irq3_req, irq7_req, kbd_stb, output wire [7:0] kbd_data, mode,
    output wire        buf_at_a0000, default_mda, speaker_on, drive_to_pc, output wire [1:0] flipper,
    output wire        am_we, output wire [16:1] am_a, output wire [1:0] am_be, output wire [15:0] am_d,       // the Amiga writes shared memory in this clock
    output wire        am_busy, am_known, output wire [16:2] am_at                       // it has a cycle under way; with an address, namely this pair of words
);
    // ---- the wires, each into a register ----
    reg s1 = 0, b1 = 0, rst = 1; reg [5:0] c1; reg [15:0] x1; always @(posedge clk) begin s1 <= zs; b1 <= zbusy; rst <= zrst; c1 <= zc; x1 <= zx; end
    reg [16:1] off; reg [1:0] view; reg wr, two, st0, st1, known; reg [1:0] be2; reg [4:0] rp;
    wire start = st0 | st1; wire [1:0] be = st0 ? c1[1:0] : be2; wire uds = be[1], lds = be[0]; wire z_read = ~wr; wire [15:0] din = x1;
    always @(posedge clk) begin
        st0 <= s1 & ~rst; st1 <= st0 & two; rp <= {rp[3:0], s1 & ~c1[5]};
        if (s1) begin off <= x1; {wr, two} <= c1[5:4]; view <= c1[1:0]; end
        if (st0) begin be2 <= c1[3:2]; off[1] <= off[1] | two; end
        known <= b1 & (known | s1);
    end
    assign am_busy = b1, am_known = known, am_at = off[16:2];
    // ---- views ----
    wire        is_io = &off[16:13];                          // 1E000-1FFFF
    wire        ok    = (is_io == (view == 2'd3));
    wire        param = (off[16:14] == 3'b110);               // 18000-1BFFF
    wire [16:1] ram_a = (param & ~buf_at_a0000) ? {3'b000, off[13:1]} : off;       // with the buffer at D0000 the parameter RAM is the start of the buffer
    // ---- registers: odd bytes, so /LDS and D7-D0 ----
    wire reg_hit; wire [7:0] reg_q; wire io_lo = start & ok & is_io & lds;
    janus_regs u_regs (.clk(clk), .rst(rst), .rd(io_lo & z_read), .wr(io_lo & ~z_read), .a({off[12:1], 1'b1}), .d(din[7:0]), .q(reg_q), .hit(reg_hit),
        .evt(pc_evt), .int2(z_int2), .pc_reset(pc_reset), .mode(mode), .buf_at_a0000(buf_at_a0000), .irq3_req(irq3_req), .irq7_req(irq7_req),
        .kbd_stb(kbd_stb), .kbd_data(kbd_data), .default_mda(default_mda), .speaker_on(speaker_on), .drive_to_pc(drive_to_pc), .flipper(flipper));
    // ---- shared RAM. RAM bit 7-0 is the even PC byte ----
    wire swap = (view == 2'd1), ram_w = start & ok & ~z_read & (view != 2'd2);
    wire we_even = ram_w & (swap ? lds : uds), we_odd = ram_w & (swap ? uds : lds) & ~(is_io & reg_hit);
    assign am_we = we_even | we_odd, am_a = ram_a; wire [15:0] ram_d = swap ? din : {din[7:0], din[15:8]};
    assign am_be = {we_odd, we_even}, am_d = ram_d; wire [15:0] ram_q;
    reg [16:0] clr = 0; reg rst_l = 1; always @(posedge clk) begin rst_l <= rst; if (rst) clr <= 0; else if (~clr[16]) clr <= clr + 1'b1; end        // cleared after every reset, through the PC's port
    assign pc_ready = clr[16] & ~rst;
    janus_ram u_ram (.clk(clk), .a_we({we_odd, we_even}), .a_addr(ram_a), .a_d(ram_d), .a_q(ram_q),
        .b_we(clr[16] ? pc_we : 2'b11), .b_addr(clr[16] ? pc_addr : clr[15:0]), .b_d(clr[16] ? pc_d : 16'h0000), .b_q(pc_q));
    // ---- read data, a register on the pins: the first word three clocks after s1, the second a clock later ----
    reg [7:0] reg_hold; reg reg_sel, okl; reg [1:0] vl; reg [15:0] rdata; wire [15:0] w = {ram_q[7:0], ram_q[15:8]};       // even PC byte first
    wire [15:0] gfx = {w[15], w[13], w[11], w[9], w[7], w[5], w[3], w[1], w[14], w[12], w[10], w[8], w[6], w[4], w[2], w[0]};
    always @(posedge clk) begin
        if (start) begin reg_hold <= reg_q; reg_sel <= is_io & reg_hit; okl <= ok; vl <= view; end                        // before reading clears it
        rdata <= ~okl ? 16'h0000 : (vl == 2'd1) ? ram_q : (vl == 2'd2) ? gfx : {w[15:8], reg_sel ? reg_hold : w[7:0]};
    end
    reg xoe; always @(posedge clk) xoe <= rp[1] | (rp[2] & two); assign zx = xoe ? rdata : 16'hzzzz;
endmodule
`default_nettype wire
