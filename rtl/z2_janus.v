// Amiga side of the bridgeboard: Zorro II slave, autoconfig, Janus windows.
//
// 512 kB window, A18-A17 choose the view:
//   00 byte   Amiga byte n = PC byte n
//   01 word   byte lanes swapped, so 68000 words match x86 words
//   10 gfx    read-only, splits CGA 2-bit pixels into two bitplanes
//   11 I/O    only 1E000-1FFFF decodes here, and only here
// Inside each 128 kB view:
//   00000 buffer 64K | 10000 colour 32K | 18000 parameter 16K | 1C000 mono 8K | 1E000 I/O 8K
//
// Every bus input is asynchronous to clk. clk may be 40 MHz or more.
`default_nettype none
module z2_janus (
    input  wire        clk,
    // Zorro II, through 74LVC16245A buffers
    input  wire        z_rst_n, z_as_n, z_uds_n, z_lds_n, z_read, z_doe, z_cfgin_n,
    input  wire [23:1] z_a,
    input  wire [15:0] z_d_in,
    output wire [15:0] z_d_out,
    output wire        z_d_oe,       // drive the Zorro data bus
    output wire        z_slave_n, z_cfgout_n, z_sel,
    output wire        z_int2,       // active high, for an open-drain driver
    input  wire        io_space,     // 1: autoconfig asks for I/O space instead of the 8 MB memory space
    // PC side, synchronous to clk. Read data arrives one clock after the address.
    input  wire [1:0]  pc_we,
    input  wire [16:1] pc_addr,      // offset in the 128 kB view
    input  wire [15:0] pc_d,
    output wire [15:0] pc_q,
    input  wire [7:0]  pc_evt,
    output wire        pc_ready,     // low while RAM is being cleared after reset
    output wire        pc_reset, irq3_req, irq7_req, kbd_stb,
    output wire [7:0]  kbd_data, mode,
    output wire        buf_at_a0000, default_mda, speaker_on, drive_to_pc,
    output wire [1:0]  flipper,
    output wire        am_we,        // the Amiga writes shared memory in this clock
    output wire [16:1] am_a,         // the word its cycle is about
    output wire [1:0]  am_be, output wire [15:0] am_d       // and what it writes, as the RAM gets it
);
    // ---- synchronisers ----
    reg [2:0] rst_s = 3'b111;
    reg [2:0] as_s = 0, ds_s = 0;
    wire ds_raw = ~z_as_n & (~z_uds_n | ~z_lds_n);
    always @(posedge clk) begin
        rst_s <= {rst_s[1:0], ~z_rst_n};
        as_s  <= {as_s[1:0], ~z_as_n};
        ds_s  <= {ds_s[1:0], ds_raw};
    end
    wire rst       = rst_s[2];
    // /CFGIN only changes between cycles. Registering it keeps it out of the fast /SLAVE path.
    reg [1:0] ci_s = 0;
    always @(posedge clk) ci_s <= {ci_s[0], ~z_cfgin_n};
    wire cfgin     = ci_s[1];
    // The third stage gives /UDS and /LDS a clock to settle against each other.
    // Keyed on the data strobe, so TAS (read then write in one /AS) works.
    reg  ds_d = 0;
    always @(posedge clk) ds_d <= ds_s[2];
    wire start     = ds_s[2] & ~ds_d;
    wire cycle_end = as_s[2] & ~as_s[1];

    // ---- address decode ----
    wire [7:0] base;
    wire configured, shutup;
    wire sel_cfg   = cfgin & ~configured & ~shutup & (z_a[23:16] == 8'hE8);
    wire sel_board = configured & (z_a[23:19] == base[7:3]);
    wire sel       = (sel_cfg | sel_board) & ~rst;

    assign z_sel      = sel;                // decode without /AS, for a fast /SLAVE
    assign z_slave_n  = ~(sel & ~z_as_n);
    assign z_cfgout_n = ~(cfgin & (configured | shutup));
    assign z_d_oe     = sel & ds_raw & z_read & z_doe;

    wire [3:0] nib;
    z2_autoconfig u_ac (.io_space(io_space), .clk(clk), .rst(rst), .wr(start & sel_cfg & ~z_read),
        .cycle_end(cycle_end), .a(z_a[6:1]), .uds(~z_uds_n), .d(z_d_in[15:12]),
        .nib(nib), .base(base), .configured(configured), .shutup(shutup));

    // ---- views ----
    wire [1:0]  view  = z_a[18:17];
    wire [16:1] off   = z_a[16:1];
    wire        is_io = &off[16:13];                 // 1E000-1FFFF
    wire        ok    = sel_board & (is_io == (view == 2'd3));
    wire        param = (off[16:14] == 3'b110);      // 18000-1BFFF

    // With the buffer at D0000 the parameter RAM is the start of the buffer.
    wire [16:1] ram_a = (param & ~buf_at_a0000) ? {3'b000, off[13:1]} : off;

    // ---- registers: odd bytes, so /LDS and D7-D0 ----
    wire       reg_hit;
    wire [7:0] reg_q;
    wire       io_lo = start & ok & is_io & ~z_lds_n;
    janus_regs u_regs (.clk(clk), .rst(rst), .rd(io_lo & z_read), .wr(io_lo & ~z_read),
        .a({off[12:1], 1'b1}), .d(z_d_in[7:0]), .q(reg_q), .hit(reg_hit),
        .evt(pc_evt), .int2(z_int2), .pc_reset(pc_reset), .mode(mode),
        .buf_at_a0000(buf_at_a0000), .irq3_req(irq3_req), .irq7_req(irq7_req),
        .kbd_stb(kbd_stb), .kbd_data(kbd_data), .default_mda(default_mda),
        .speaker_on(speaker_on), .drive_to_pc(drive_to_pc), .flipper(flipper));

    // ---- shared RAM. RAM bit 7-0 is the even PC byte ----
    wire        swap  = (view == 2'd1);
    wire        ram_w = start & ok & ~z_read & (view != 2'd2);
    wire        we_even = ram_w & (swap ? ~z_lds_n : ~z_uds_n);
    wire        we_odd  = ram_w & (swap ? ~z_uds_n : ~z_lds_n) & ~(is_io & reg_hit);
    assign am_we = we_even | we_odd, am_a = ram_a;
    wire [15:0] ram_d = swap ? z_d_in : {z_d_in[7:0], z_d_in[15:8]};
    assign am_be = {we_odd, we_even}, am_d = ram_d;
    wire [15:0] ram_q;

    // Clear the RAM after every reset, through the PC port.
    reg [16:0] clr = 0;
    always @(posedge clk)
        if (rst & ~rst_s[1]) clr <= 0;               // reset released: start the sweep
        else if (~clr[16])   clr <= clr + 1'b1;
    assign pc_ready = clr[16] & ~rst;

    janus_ram u_ram (.clk(clk),
        .a_we({we_odd, we_even}), .a_addr(ram_a), .a_d(ram_d), .a_q(ram_q),
        .b_we(clr[16] ? pc_we : 2'b11), .b_addr(clr[16] ? pc_addr : clr[15:0]),
        .b_d(clr[16] ? pc_d : 16'h0000), .b_q(pc_q));

    // ---- read data, captured once and held for the rest of the cycle ----
    reg [1:0]  rd_pipe = 0;
    reg [7:0]  reg_hold;
    reg        reg_sel;
    reg [15:0] rdata = 16'hFFFF;
    wire [15:0] w = {ram_q[7:0], ram_q[15:8]};       // even PC byte first
    wire [15:0] gfx = {w[15], w[13], w[11], w[9], w[7], w[5], w[3], w[1],
                       w[14], w[12], w[10], w[8], w[6], w[4], w[2], w[0]};
    always @(posedge clk) begin
        rd_pipe <= {rd_pipe[0], start & z_read & sel};
        if (start) begin
            reg_hold <= reg_q;                       // snapshot before read-to-clear
            reg_sel  <= is_io & reg_hit;
        end
        if (rd_pipe[1])
            rdata <= sel_cfg     ? {nib, 12'hFFF} :
                     ~ok         ? 16'h0000 :
                     swap        ? ram_q :
                     view == 2'd2 ? gfx :
                     {w[15:8], reg_sel ? reg_hold : w[7:0]};
    end
    assign z_d_out = rdata;
endmodule
`default_nettype wire
