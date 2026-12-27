// Lets the Amiga drive the ISA slots directly, with no 386 fitted.
// A second autoconfig board on the same card: 128 kB, manufacturer 2011 (the ID set aside for
// hackers' test boards; do not ship with it), product 1.
//
//   00000-0FEFF  ISA I/O ports 0000-FEFF
//   0FF00-0FFFF  registers of this bridge (below)
//   10000-1FFFF  64 kB window on ISA memory, address bits 23-16 from PAGE
//
// Byte n of a window is ISA byte n. Words move two bytes in the same order, so a disk sector
// arrives in the right order but a 16-bit register looks byte-swapped; CTRL bit 3 swaps words.
//
// Registers, 16 bits each, big-endian:
//   FF00 ID     reads 4953 ("IS")
//   FF02 PAGE   bits 7-0
//   FF04 CTRL   0 hold ISA in reset, 1 refresh on, 2 interrupts on, 3 swap bytes of words. Reset: 0002
//   FF06 STAT   0 a cycle timed out (write 1 to clear), 1 last card was 16-bit, 2 ISA still in reset
//   FF08 IRQ    live lines        FF0A PEND  latched rising edges, write 1 to clear       FF0C MASK 1 = enabled
//   bit numbers are ISA IRQ numbers; bit 0 is IOCHCK# (inverted)
`default_nettype none
module z2_isa (
    input  wire        clk,
    input  wire        z_rst_n, z_as_n, z_uds_n, z_lds_n, z_read, z_doe, z_cfgin_n,
    input  wire [23:1] z_a,
    input  wire [15:0] z_d_in,
    output wire [15:0] z_d_out,
    output wire        z_d_oe, z_slave_n, z_cfgout_n, z_int2, z_sel,
    output wire        z_wait,          // active high: pull XRDY low
    // ISA pins
    input  wire [15:0] ad_in, output wire [15:0] ad_out, output wire ad_oe,
    output wire        le_hi, le_lo, dbuf_oe_n, dbuf_to_isa,
    output wire        bclk, bale, memr_n, memw_n, smemr_n, smemw_n, ior_n, iow_n, refresh_n, resetdrv,
    input  wire        iochrdy, memcs16_n, iocs16_n,
    output wire        sh_ld_n, sh_clk, input wire sh_d
);
    parameter RESET_CLKS = 50000;
    reg [2:0] rst_s = 3'b111, as_s = 0, ds_s = 0; reg [1:0] ci_s = 0; reg ds_d = 0;
    wire ds_raw = ~z_as_n & (~z_uds_n | ~z_lds_n);
    always @(posedge clk) begin
        rst_s <= {rst_s[1:0], ~z_rst_n}; as_s <= {as_s[1:0], ~z_as_n};
        ds_s  <= {ds_s[1:0], ds_raw};    ci_s <= {ci_s[0], ~z_cfgin_n}; ds_d <= ds_s[2];
    end
    wire rst = rst_s[2], cfgin = ci_s[1], start = ds_s[2] & ~ds_d, cycle_end = as_s[2] & ~as_s[1];

    wire [7:0] base; wire configured, shutup; wire [3:0] nib;
    wire sel_cfg   = cfgin & ~configured & ~shutup & (z_a[23:16] == 8'hE8);
    wire sel_board = configured & (z_a[23:17] == base[7:1]);
    wire sel       = (sel_cfg | sel_board) & ~rst;
    assign z_sel      = sel;                // decode without /AS, for a fast /SLAVE
    assign z_slave_n  = ~(sel & ~z_as_n);
    assign z_cfgout_n = ~(cfgin & (configured | shutup));
    assign z_d_oe     = sel & ds_raw & z_read & z_doe;
    z2_autoconfig #(.TYPE(8'hC2), .PRODUCT(8'h01), .MFR(16'd2011)) u_ac (.io_space(1'b0), .clk(clk), .rst(rst),
        .wr(start & sel_cfg & ~z_read), .cycle_end(cycle_end), .a(z_a[6:1]), .uds(~z_uds_n), .d(z_d_in[15:12]),
        .nib(nib), .base(base), .configured(configured), .shutup(shutup));

    wire is_reg = ~z_a[16] & (&z_a[15:8]);
    wire is_isa = sel_board & ~is_reg;
    // XRDY has to go low within 60 ns of /AS, so this path is combinational.
    reg  finished;
    assign z_wait = is_isa & ~rst & ~z_as_n & ~finished;

    reg [7:0] page; reg [3:0] ctrl; reg tmo, was16; reg [15:0] pend, mask, rdata;
    wire [15:0] level_raw, rise_raw;
    wire [15:0] fix = 16'h0001;                          // IOCHCK# is active low
    wire [15:0] level = level_raw ^ fix;
    wire [15:0] rise;
    reg  chk_d; always @(posedge clk) chk_d <= level[0];
    assign rise = {rise_raw[15:1], level[0] & ~chk_d & ~rst};

    reg req, r_we, r_io; reg [1:0] r_be; reg [23:0] r_a; reg [15:0] r_d;
    wire m_done, m_tmo, m_16, m_rst; wire [15:0] m_q;
    wire sw = ctrl[3] & ~z_uds_n & ~z_lds_n;
    wire word_now = r_be == 2'b11;
    wire wr = start & sel_board & is_reg & ~z_read;
    wire [15:0] bm = {{8{~z_uds_n}}, {8{~z_lds_n}}};     // byte lanes being written
    assign z_int2 = ctrl[2] & |(pend & mask);

    always @(posedge clk)
        if (rst) begin
            page <= 0; ctrl <= 4'h2; tmo <= 0; was16 <= 0; pend <= 0; mask <= 0; rdata <= 16'hFFFF;
            req <= 0; r_we <= 0; r_io <= 0; r_be <= 0; r_a <= 0; r_d <= 0; finished <= 0;
        end else begin
            pend <= (pend & ~((wr && z_a[7:1] == 7'h05) ? (z_d_in & bm) : 16'h0000)) | rise;
            if (~ds_s[1]) finished <= 0;
            if (start & is_isa) begin
                req <= 1; r_we <= ~z_read; r_io <= ~z_a[16];
                r_a  <= z_a[16] ? {page, z_a[15:1], 1'b0} : {8'h00, z_a[15:1], 1'b0};
                r_be <= {~z_lds_n, ~z_uds_n};
                r_d  <= sw ? z_d_in : {z_d_in[7:0], z_d_in[15:8]};
            end
            if (m_done) begin
                req <= 0; finished <= 1; was16 <= m_16;
                if (m_tmo) tmo <= 1;
                rdata <= m_tmo ? 16'hFFFF : (ctrl[3] & word_now) ? m_q : {m_q[7:0], m_q[15:8]};
            end
            if (start & sel_cfg & z_read) rdata <= {nib, 12'hFFF};
            if (start & sel_board & is_reg & z_read) case (z_a[7:1])
                7'h00: rdata <= 16'h4953;
                7'h01: rdata <= {8'h00, page};
                7'h02: rdata <= {12'h000, ctrl};
                7'h03: rdata <= {13'h0000, m_rst, was16, tmo};
                7'h04: rdata <= level;
                7'h05: rdata <= pend;
                7'h06: rdata <= mask;
                default: rdata <= 16'h0000;
            endcase
            if (wr) case (z_a[7:1])
                7'h01: if (~z_lds_n) page <= z_d_in[7:0];
                7'h02: if (~z_lds_n) ctrl <= z_d_in[3:0];
                7'h03: if (~z_lds_n & z_d_in[0]) tmo <= 0;
                7'h06: mask <= (mask & ~bm) | (z_d_in & bm);
                default: ;
            endcase
        end
    assign z_d_out = rdata;

    isa_master #(.RESET_CLKS(RESET_CLKS)) u_m (.clk(clk), .rst(rst), .req(req), .we(r_we), .io(r_io), .addr(r_a), .be(r_be),
        .wdata(r_d), .rdata(m_q), .done(m_done), .timeout(m_tmo), .was16(m_16), .dma(1'b0), .dma_ch(3'd0), .dma_tc(1'b0), .aen(), .tc(), .dack(), .refresh_en(ctrl[1]), .reset_cmd(ctrl[0]),
        .busy_reset(m_rst), .ad_in(ad_in), .ad_out(ad_out), .ad_oe(ad_oe), .le_hi(le_hi), .le_lo(le_lo),
        .dbuf_oe_n(dbuf_oe_n), .dbuf_to_isa(dbuf_to_isa), .bclk(bclk), .bale(bale), .memr_n(memr_n), .memw_n(memw_n),
        .smemr_n(smemr_n), .smemw_n(smemw_n), .ior_n(ior_n), .iow_n(iow_n), .refresh_n(refresh_n), .resetdrv(resetdrv),
        .iochrdy(iochrdy), .memcs16_n(memcs16_n), .iocs16_n(iocs16_n));
    isa_irq u_i (.clk(clk), .rst(rst), .sh_ld_n(sh_ld_n), .sh_clk(sh_clk), .sh_d(sh_d), .level(level_raw), .rise(rise_raw));
endmodule
`default_nettype wire
