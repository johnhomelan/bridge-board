// Zorro FPGA (MachXO2-1200): the card's end of the Amiga's bus, as a Zorro II or a Zorro III board. It needs no loading from a flash chip, so it is there
// when the Amiga begins to look for boards.
//
// The slot says which bus it is: pin 91 is ground on a Zorro II backplane and floats on a Zorro III one. A jumper can hold the card to Zorro II.
// Either way it is configured at E80000 with Zorro II cycles, which a Zorro III bus has too, as the bus specification allows. In a Zorro III slot it then
// answers Zorro III cycles, up to 32 bits at once, and nothing else. It does no burst cycles (/MTACK).
//
// Pins A23-A8 and D15-D0 of the connector carry more on a Zorro III bus: first A31-A8, then D31-D0.
//      connector    Zorro II   Zorro III, address  Zorro III, data
//      A15-A8       A15-A8     A15-A8              D7-D0
//      A23-A16      A23-A16    A23-A16             D15-D8
//      D15-D8       D15-D8     A31-A24             D31-D24
//      D7-D0        D7-D0      -                   D23-D16
//      A1           A1         /LOCK
//      /AS /UDS /LDS           /CCS /DS3 /DS2
//
// The shared memory is in the bridge FPGA, on the same clock. An operation there goes over 16 + 6 wires:
//      clock 0      zs; x: word address; c: write, two words, -, -, view
//      clock 1      x: first word written; c: bytes of the second word, bytes of the first (high, low each)
//      clock 2      x: second word written
//      clock 4, 5   x: the words read
// busy tells the bridge that a cycle, or a pair held together by /AS or /LOCK, is under way: the PC then keeps away from that word.
`default_nettype none
module fpga_zorro (
    input  wire        clk50,
    // the bus, through buffers for 5 V
    input  wire        z_rst_n, z_as_n, z_uds_n, z_lds_n, z_read, z_doe, z_cfgin_n, z_fcs_n, z_ds1_n, z_ds0_n, z_berr_n, z_sense3, input wire [2:0] z_fc,
    input  wire [7:1]  z_al, inout wire [23:8] z_am, inout wire [15:0] z_d,
    output wire        z_slave_n, z_cfgout_n, z_dtack_n, z_cinh_n, z3_on, led,     // /DTACK and /CINH open a driver to ground. z3_on: from now on Zorro III cycles only. led: configured
    output wire        am_oe_n, output reg am_out, output wire d_oe_n, output reg d_out,          // buffers of A23-A8 and D15-D0, on and outwards
    input  wire        jp_z2_n, jp_io_n,                      // jumpers: Zorro II in any slot; Zorro II I/O space, which is not cached
    // to the bridge FPGA
    output reg         zs, busy, output wire zrst, output reg [5:0] zc, inout wire [15:0] zx
);
    wire clk = clk50; integer i;
    reg [1:0] rs = 2'b11; always @(posedge clk) rs <= {rs[0], ~z_rst_n}; wire rst = rs[1]; assign zrst = rst;
    reg z3 = 0; always @(posedge clk) if (rst) z3 <= z_sense3 & jp_z2_n;            // which bus it is, looked at while the Amiga is in reset
    reg [1:0] ci = 0; always @(posedge clk) ci <= {ci[0], ~z_cfgin_n};

    // ---- autoconfig ----
    reg [31:16] base; reg configured, shutup, pcfg, pshut; reg s48, s44; reg [3:0] nib; wire [15:0] din = z_d; wire [6:0] cr = {z_al[6:1], 1'b0};
    localparam [7:0] PRODUCT = 8'h67; localparam [15:0] MFR = 16'h0201; wire [7:0] TYPE = z3 ? 8'h84 : 8'hC4, FLAGS = z3 ? 8'h10 : {jp_io_n, 7'd0};       // 512 KB
    always @* case (cr)
        7'h00: nib = TYPE[7:4]; 7'h02: nib = TYPE[3:0]; 7'h04: nib = ~PRODUCT[7:4]; 7'h06: nib = ~PRODUCT[3:0]; 7'h08: nib = ~FLAGS[7:4]; 7'h0A: nib = ~FLAGS[3:0];
        7'h10: nib = ~MFR[15:12]; 7'h12: nib = ~MFR[11:8]; 7'h14: nib = ~MFR[7:4]; 7'h16: nib = ~MFR[3:0]; 7'h40, 7'h42: nib = 4'h0; default: nib = 4'hF; endcase
    // ---- Zorro II decoding, by gates alone: /SLAVE must not wait ----
    wire sel_cfg = ci[1] & ~configured & ~shutup & (z_am[23:16] == 8'hE8), sel_brd = configured & ~z3 & (z_am[23:19] == base[23:19]), sel2 = (sel_cfg | sel_brd) & ~rst;
    wire as = ~z_as_n, ds2 = as & (~z_uds_n | ~z_lds_n);
    // ---- Zorro III: everything is caught as /FCS falls. The comparison has settled by then: the address is out 15 ns before ----
    wire match3 = z3 & configured & (z_d[15:8] == base[31:24]) & (z_am[23:19] == base[23:19]) & (z_fc[1] ^ z_fc[0]);
    reg hit3 = 0, lk3 = 0; reg [18:2] a3; reg rd3; always @(negedge z_fcs_n) begin hit3 <= match3; a3 <= {z_am[18:8], z_al[7:2]}; rd3 <= z_read; lk3 <= match3 & ~z_al[1]; end
    wire on3 = hit3 & ~z_fcs_n & ~rst;
    assign z3_on = z3 & configured, led = configured;         // z3_on lets the gate at /SLAVE act: not before the card has its address, because that is given with Zorro II cycles, /FCS high
    assign z_slave_n = ~((sel2 & as) | on3), z_cinh_n = ~on3, z_cfgout_n = ~(ci[1] & (configured | shutup));

    // ---- when the strobes are there. What belongs to a Zorro III cycle is cleared by its end itself, so nothing is left over for the next one, however soon it comes ----
    reg [2:0] a_s, d_s, t_s; always @(posedge clk) begin a_s <= {a_s[1:0], as}; d_s <= {d_s[1:0], ds2}; t_s <= {t_s[1:0], ~(z_uds_n & z_lds_n & z_ds1_n & z_ds0_n)}; end
    reg [1:0] f_s = 0; reg gone3 = 0, done3 = 0;
    wire go2 = d_s[1] & ~d_s[2] & sel2 & ~z3 & ~sel_cfg, cfg_go = d_s[1] & ~d_s[2] & sel_cfg;
    wire quick = rd3 & (a3[18:17] != 3);                     // shared memory may be read, all four bytes, before the strobes say which are wanted; the registers may not
    wire go3 = f_s[1] & ~gone3 & (quick | (t_s[2] & t_s[1])); // a clock more, for the four strobes to agree
    always @(posedge clk or negedge on3) if (~on3) begin f_s <= 0; gone3 <= 0; done3 <= 0; end
        else begin f_s <= {f_s[0], 1'b1}; if (go3) gone3 <= 1; if ((q[1] & wr) | (q[4] & ~wr & ~two) | (q[5] & ~wr & two)) done3 <= 1; end
    wire hi = quick | ~z_uds_n | ~z_lds_n, lo = quick | ~z_ds1_n | ~z_ds0_n;
    // ---- an operation ----
    reg [5:0] q; reg two, wr, only_lo; reg [15:0] xo; reg xoe; assign zx = xoe ? xo : 16'hzzzz; reg [31:0] rq; reg cfg_rd; reg [15:0] w2;
    always @(posedge clk) begin
        zs <= 0; xoe <= 0; q <= {q[4:0], 1'b0}; cfg_rd <= sel_cfg & z_read;
        busy <= z3 ? (on3 | (lk3 & ~z_al[1])) : (as & sel_brd);
        if (rst) begin q <= 0; two <= 0; wr <= 0; only_lo <= 0; xo <= 0; rq <= 32'hFFFFFFFF; zc <= 0; busy <= 0; w2 <= 0; end
        else begin
            if (go2 | go3) begin
                zs <= 1; q[0] <= 1; xoe <= 1; two <= go3 & hi & lo; wr <= go3 ? ~rd3 : ~z_read; only_lo <= go3 & ~hi;
                xo <= go3 ? {a3[16:2], ~hi} : {z_am[16:8], z_al[7:1]}; zc <= {go3 ? ~rd3 : ~z_read, go3 & hi & lo, 2'b00, go3 ? a3[18:17] : z_am[18:17]};
            end
            if (q[0]) begin                                  // the first word, and which bytes of both
                zc <= {2'b00, ~z_ds1_n, ~z_ds0_n, only_lo ? {~z_ds1_n, ~z_ds0_n} : {~z_uds_n, ~z_lds_n}}; xo <= only_lo ? {z_am[23:16], z_am[15:8]} : z_d; xoe <= wr;
                w2 <= {z_am[23:16], z_am[15:8]};
            end
            if (q[1]) begin xo <= w2; xoe <= wr & two; end
            if (q[4] & ~wr) begin if (only_lo) rq[15:0] <= zx; else rq[31:16] <= zx; end
            if (q[5] & ~wr & two) rq[15:0] <= zx;
            if (cfg_go) rq[31:16] <= {nib, 12'hFFF};
        end
    end
    // ---- the address that the Amiga gives. A Zorro III board gets A23-A16 at 48 and then A31-A16 or A31-A24 at 44 from Kickstart; the other order works as well ----
    always @(posedge clk)
        if (rst) begin base <= 0; configured <= 0; shutup <= 0; pcfg <= 0; pshut <= 0; s48 <= 0; s44 <= 0; end
        else begin
            if (cfg_go & ~z_read & ~z_uds_n) case (cr)
                7'h4A: if (~z3) base[19:16] <= z_d[15:12];                // the low half comes first
                7'h48: if (z3) begin base[23:16] <= z_d[15:8]; s48 <= 1; if (s44) pcfg <= 1; end else begin base[23:20] <= z_d[15:12]; pcfg <= 1; end
                7'h44: if (z3) begin base[31:24] <= z_d[15:8]; s44 <= 1; if (~z_lds_n) base[23:16] <= z_d[7:0]; if (~z_lds_n | s48) pcfg <= 1; end
                7'h4C: pshut <= 1;
                default: ;
            endcase
            if (a_s[2] & ~a_s[1]) begin if (pcfg) configured <= 1; if (pshut) shutup <= 1; pcfg <= 0; pshut <= 0; end      // between two cycles
        end
    // ---- driving the bus. The end of the cycle switches everything off by gates alone, as a Zorro III card has 15 ns. Gates on the board (U45-U49) do the same
    // from /FCS itself, which is quicker than through this chip; at its start the buffers are off while they turn ----
    reg up2, dt3 = 0, up3 = 0, av = 0, dv; wire rd2 = sel2 & z_read & ds2 & z_doe, z2c = ~z3 | cfg_rd;  // z2c: a Zorro II cycle
    wire live = on3 | (z2c & as); initial begin am_out = 0; d_out = 0; dv = 0; up2 = 0; end
    always @(posedge clk or negedge live) if (~live) begin d_out <= 0; dv <= 0; up2 <= 0; end
        else begin d_out <= z2c ? sel2 & z_read : rd3 & f_s[1]; dv <= d_out; up2 <= dv; end
    always @(posedge clk or negedge on3) if (~on3) begin am_out <= 0; av <= 0; up3 <= 0; dt3 <= 0; end
        else begin am_out <= rd3 & f_s[1]; av <= am_out; up3 <= av & done3; dt3 <= rd3 ? up3 : done3; end
    wire r3 = on3 & rd3 & up3 & z_doe & z_berr_n, turn = on3 & rd3 & f_s[0];
    assign d_oe_n = ~((z2c & rd2 & up2) | r3 | (~d_out & ~dv & ~turn & ~(z2c & sel2 & as & z_read)));
    assign am_oe_n = ~(r3 | (~am_out & ~av & ~turn));
    assign z_d = (live & dv) ? rq[31:16] : 16'hzzzz, z_am = (on3 & av) ? {rq[15:8], rq[7:0]} : 16'hzzzz;
    assign z_dtack_n = ~(on3 & dt3);
endmodule
`default_nettype wire
