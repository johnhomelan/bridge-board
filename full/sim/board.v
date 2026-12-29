// The full card as wired: both FPGAs, bus buffers, SRAM, flash, ISA latches and shift registers.
// The 486, the Amiga and the ISA cards are driven by the test bench.
`default_nettype none
module board #(parameter ROM_BYTES = 262144, parameter BANKS = 1, parameter TC = 0, parameter TB = 0) (
    input  wire        clk, input wire [1:0] jp_n, input wire jp_io_n, jp_vga_n, output wire ck2,
    // 486 pins
    output wire        c_reset, c_boff_n, c_brdy_n, c_ken_n, c_eads_n, c_a20m_n, c_intr, c_nmi, input wire c_float, c_ads_n, c_wr, c_dc, c_mio, c_blast_n, c_ferr_n, c_lock_n,
    output wire [31:4] c_ia,                                // the address pins when the card drives them (invalidation)
    input  wire [31:2] c_a, input wire [3:0] c_be_n, input wire [31:0] c_do, input wire c_doe, output wire [31:0] c_di,
    // Zorro
    input  wire        z_rst_n, z_as_n, z_uds_n, z_lds_n, z_read, z_doe, z_cfgin_n, input wire [23:1] z_a, input wire [15:0] z_do, input wire z_oe,
    output wire [15:0] z_di, output wire z_slave_n, z_cfgout_n, z_int2,
    // ISA
    output reg  [23:0] i_a, output reg i_sbhe_n, output wire [15:0] i_dw, input wire [15:0] i_dr, output wire i_bclk, i_bale, i_memr_n, i_memw_n, i_smemr_n, i_smemw_n,
    output wire        i_ior_n, i_iow_n, i_refresh_n, i_reset, i_aen, i_tc, output wire [7:0] i_dack_n,
    input  wire        i_iochrdy, i_memcs16_n, i_iocs16_n, input wire [7:0] i_drq, input wire [15:0] i_irq,
    output wire        v_clk, output wire [1:0] v_d,         // to the Pico 2
    output wire        speaker, output wire [7:0] post, output wire [7:0] fights
);
    wire [24:2] la; wire [3:0] lbe_n; wire [31:0] ld; wire atc, db, dtc, soe, swe, fcs, fsck, fsi; wire ab = c_reset | atc; reg fso; wire [5:0] l1x, l2x; 
`ifdef VERILATOR
    wire cup = 1, bup = 1;
`else
    reg cup = 0, bup = 0; initial begin #(TC) @(negedge clk) cup = 1; end initial begin #(TB) @(negedge clk) bup = 1; end
`endif
    
    // an FPGA that is still loading: its clock stands still and the link wires show what Lattice's pins do meanwhile
    reg [5:0] nz; always @(posedge clk) nz <= $random; wire [5:0] l1, l2;
`ifdef DELAYS
    wire [5:0] m1, m2, n1, n2; dly #(6, 1, `D_LK1) y0 (cup ? l1x : 6'b000111, m1); dly #(6, 0, 0.3, 1.5, 0.3, 1.0) y1 (m1, n1); dly #(6, 1, `I_LK1) y2 (n1, l1);
    dly #(6, 1, `D_LK2) y3 (bup ? l2x : {2'b11, nz[3:0]}, m2); dly #(6, 0, 0.3, 1.5, 0.3, 1.0) y4 (m2, n2); dly #(6, 1, `I_LK2) y5 (n2, l2);
`else
    assign l1 = cup ? l1x : 6'b000111, l2 = bup ? l2x : {2'b11, nz[3:0]};
`endif
    // 486 buffers.
`ifdef DELAYS
    // The same wiring with delays (delays.v). la, lbe_n and ld are what the FPGA sees; the SRAM and the 486 see the lines at other moments.
    wire p_cr, p_atc, p_db, p_dtc, p_soe, p_swe, p_bof, p_brd, p_ken, p_ead, p_a20, p_int, p_nmi, r_cr, r_atc, r_db, r_dtc, soe_s, swe_s;
    dly #(1, 1, `D_RST) d0 (p_cr, r_cr);    dly #(1, 0, 1.3, 1.3, 0.8, 0.8) e0 (r_cr, c_reset);
    dly #(1, 1, `D_ATC) d1 (p_atc, r_atc);  dly #(1, 0, 1.3, 1.3, 0.8, 0.8) e1 (r_atc, atc);
    dly #(1, 1, `D_DB)  d2 (p_db, r_db);    dly #(1, 0, 1.3, 1.3, 0.8, 0.8) e2 (r_db, db);
    dly #(1, 1, `D_DTC) d3 (p_dtc, r_dtc);  dly #(1, 0, 1.3, 1.3, 0.8, 0.8) e3 (r_dtc, dtc);
    dly #(1, 1, `D_SOE) d4 (p_soe, soe);    dly #(1, 0, 7.9, 7.9, 3.7, 3.7) e4 (soe, soe_s);
    pin2 #(`D_WUP, `D_WDN) d5 (p_swe, swe);    dly #(1, 0, 7.9, 7.9, 3.7, 3.7) e5 (swe, swe_s);
    wire [6:0] cq; dly #(7, 1, `D_CTL) d6 ({p_bof, p_brd, p_ken, p_ead, p_a20, p_int, p_nmi}, cq);
    dly #(7, 0, 0.7, 1.3, 0.6, 0.8) e6 (cq, {c_boff_n, c_brdy_n, c_ken_n, c_eads_n, c_a20m_n, c_intr, c_nmi});
    // inputs of the FPGA: buffer U6 or U8-U11 and track, then pad and routing to the first register
    wire [5:0] ci, co; dly #(6, 0, 2.0, 6.0, 1.5, 3.0) e7 ({c_ads_n, c_wr, c_dc, c_mio, c_a[31], c_blast_n}, ci);
    wire a33_, a40_; dly #(1, 1, `I_ADS) ff0 (ci[5], a33_); dly #(1, 1, `I_AD40) ff4 (ci[5], a40_); assign co[5] = (u_cpu.speed == 2) ? a40_ : a33_; dly #(1, 1, `I_WR) ff1 (ci[4], co[4]); dly #(3, 1, `I_CTL) ff2 (ci[3:1], co[3:1]); dly #(1, 1, `I_BLA) ff3 (ci[0], co[0]);
    wire cl_, clk_n; dly #(1, 0, 2.0, 6.0, 1.5, 3.0) e8 (c_lock_n, cl_); dly #(1, 1, `I_LCK) ff5 (cl_, clk_n);
    // address: 486 or FPGA drives. LA24-LA23 go through U33 to the chip selects.
    wire [22:0] ao_r = u_cpu.own ? u_cpu.oa[24:2] : 23'bz; wire [22:0] ab_o, ao, as1, as2, sa_, af, afp; wire [3:0] bo_r = u_cpu.own ? ~u_cpu.obe : 4'bz; wire [3:0] bb_o, bo, bs1, bs2, sb_, bf, bfp;
    swt #(27, 5.5, 6.6, 2.0, 1.5) g0 ({c_a[24:2], c_be_n}, ~ab, {ab_o, bb_o});
    dly #(23, 1, `D_LA) d8 (ao_r, ao); dly #(4, 1, `D_LBE) d9 (bo_r, bo);
    dly #(21, 0, 2.5, 12.6, 1.5, 11.7) h0 (ab_o[20:0], as1[20:0]); dly #(2, 0, 4.0, 20.8, 2.5, 18.0) h1 (ab_o[22:21], as1[22:21]); dly #(4, 0, 2.5, 8.0, 1.5, 4.5) h2 (bb_o, bs1);
    dly #(21, 0, 0.5, 8.1, 0.5, 9.7) h3 (ao[20:0], as2[20:0]);     dly #(2, 0, 2.0, 16.3, 1.5, 15.0) h4 (ao[22:21], as2[22:21]);   dly #(4, 0, 0.5, 3.5, 0.5, 2.5) h5 (bo, bs2);
    assign sa_ = as1, sa_ = as2, sb_ = bs1, sb_ = bs2;
    dly #(23, 0, 2.0, 12.6, 1.2, 10.5) h6 (ab_o, af); dly #(23, 1, `I_LA) h7 (af, afp); dly #(4, 0, 2.0, 7.1, 1.2, 3.9) h8 (bb_o, bf); dly #(4, 1, `I_LBE) h9 (bf, bfp);
    assign la = u_cpu.own ? 23'bz : afp; assign lbe_n = u_cpu.own ? 4'bz : bfp;
    // data
    wire [31:0] do_r = u_cpu.od_oe ? u_cpu.od : 32'bz; wire [31:0] dw, dof, dsr, ds_, df_, db_, s1, s2, q1, q2, w1, w2, dfp, dbo;
    swt #(32, 5.5, 6.6, 2.0, 1.5) g1 (c_do, ~db & ~dtc, dw); dly #(32, 1, `D_LD) da (do_r, dof);
    dly #(32, 0, 2.5, 8.2, 1.5, 4.5) k0 (dw, s1);  dly #(32, 0, 0.5, 3.7, 0.5, 2.5) k1 (dof, s2); assign ds_ = s1, ds_ = s2, ds_ = dsr;     // at the SRAM
    dly #(32, 0, 2.0, 7.3, 1.2, 4.1) k2 (dw, q1);  dly #(32, 0, 0.5, 5.5, 0.5, 7.1) k3 (dsr, q2); assign df_ = q1, df_ = q2;                // at the FPGA
    dly #(32, 0, 0.5, 5.5, 0.5, 5.7) k4 (dsr, w1); dly #(32, 0, 0.5, 5.5, 0.5, 5.7) k5 (dof, w2); assign db_ = w1, db_ = w2;                // at the 486's buffers
    pullup pd [31:0] (df_); pullup pb [31:0] (db_);
    dly #(32, 1, `I_LD) k6 (df_, dfp); assign ld = u_cpu.od_oe ? 32'bz : dfp;
    dly #(32, 0, 1.5, 4.5, 1.0, 2.0) k7 (db_, dbo); swt #(32, 5.5, 6.6, 2.0, 1.5) g2 (dbo, ~db & dtc, c_di);
    wire [22:0] aia; dly #(23, 0, 2.0, 12.6, 1.5, 11.7) h10 (ao, aia); assign c_ia = (~c_reset & atc) ? {7'd0, aia[22:2]} : 28'h5555555;    // back to the 486, for EADS#
    wire sw_; wire [22:0] swa; wire [31:0] swd; wire [3:0] swb;
    sram_t #(BANKS) u_s (.a(sa_), .be_n(sb_), .oe_n(soe_s), .we_n(swe_s), .di(ds_), .do_(dsr), .mem(ram[sa_]), .wr(sw_), .wa(swa), .wd(swd), .wbe(swb));
    `define PIN(x, y) x
`else
    assign la    = ab ? 23'bz : c_a[24:2];
    assign lbe_n = ab ? 4'bz  : c_be_n;
    assign ld    = (~db & ~dtc) ? c_do : 32'bz;
    assign c_di  = (~db & dtc) ? ld : 32'hDEADBEEF;
    assign c_ia = (~c_reset & atc) ? {7'd0, la[24:4]} : 28'h5555555;
    `define PIN(x, y) y
`endif
    fpga_cpu #(.ROM_BYTES(ROM_BYTES)) u_cpu (.clk50(clk & cup), .cpu_clk(ck2), .cpu_reset(`PIN(p_cr, c_reset)), .cpu_boff_n(`PIN(p_bof, c_boff_n)), .cpu_brdy_n(`PIN(p_brd, c_brdy_n)), .cpu_ken_n(`PIN(p_ken, c_ken_n)), .cpu_eads_n(`PIN(p_ead, c_eads_n)), .cpu_a20m_n(`PIN(p_a20, c_a20m_n)), .cpu_intr(`PIN(p_int, c_intr)), .cpu_nmi(`PIN(p_nmi, c_nmi)),
        .cpu_ads_n(`PIN(co[5], c_ads_n)), .cpu_wr(`PIN(co[4], c_wr)), .cpu_dc(`PIN(co[3], c_dc)), .cpu_mio(`PIN(co[2], c_mio)), .cpu_a31(`PIN(co[1], c_a[31])), .cpu_blast_n(`PIN(co[0], c_blast_n)), .cpu_lock_n(`PIN(clk_n, c_lock_n)), .la(la), .lbe_n(lbe_n), .ld(ld),
        .abuf_to_cpu(`PIN(p_atc, atc)), .dbuf_oe_n(`PIN(p_db, db)), .dbuf_to_cpu(`PIN(p_dtc, dtc)), .sr_oe_n(`PIN(p_soe, soe)), .sr_we_n(`PIN(p_swe, swe)),
        .fl_cs_n(fcs), .fl_sck(fsck), .fl_si(fsi), .fl_so(fso), .lk_out(l1x), .lk_in(l2), .speaker(speaker));
    assign post = u_cpu.post;

    // ---- SRAM, BANKS x 8 MB, written as WE# goes high ----
    reg [31:0] ram [0:2097152*BANKS-1] /*verilator public*/;
    wire [22:0] ra = la[24:2]; wire fitted = ({1'b0, la[24:23]} < BANKS);
`ifdef DELAYS
    always @(posedge sw_) begin if (swb[0]) ram[swa][7:0] <= swd[7:0]; if (swb[1]) ram[swa][15:8] <= swd[15:8]; if (swb[2]) ram[swa][23:16] <= swd[23:16]; if (swb[3]) ram[swa][31:24] <= swd[31:24]; end
`else
    pullup pu [31:0] (ld);                                     // an empty bank reads as nothing in particular
    assign ld = (fitted & ~soe & swe) ? ram[ra] : 32'bz;
    // (the simulation takes the write at the falling clock edge that ends the pulse)
    always @(negedge u_cpu.clk) if (fitted & (u_cpu.we_p ^ u_cpu.we_n)) begin
        if (~lbe_n[0]) ram[ra][7:0] <= ld[7:0];     if (~lbe_n[1]) ram[ra][15:8] <= ld[15:8];
        if (~lbe_n[2]) ram[ra][23:16] <= ld[23:16]; if (~lbe_n[3]) ram[ra][31:24] <= ld[31:24];
    end
`endif

    // ---- BIOS flash: read command only, from 200000 ----
    reg [7:0] flash [0:262147] /*verilator public*/; reg [5:0] fc; reg [31:0] fcmd; reg [21:0] fb;
    wire [18:0] fa = fb[21:3]; initial begin fc = 0; fb = 0; fso = 0; end
    always @(posedge fsck or posedge fcs) if (fcs) fc <= 0; else if (fc != 32) begin fc <= fc + 1'b1; fcmd <= {fcmd[30:0], fsi}; end
    always @(negedge fsck or posedge fcs) if (fcs) begin fb <= 0; end else if (fc >= 32) begin fso <= flash[fa][7 - fb[2:0]]; fb <= fb + 1'b1; end

    // ---- bridge FPGA ----
    wire [15:0] zad, iad; wire zab, zdb, zdd, lh, ll, idb, idd, shl, shc, led; wire [2:0] dk;
`ifdef DELAYS
    // Zorro: buffers and tracks both ways, the FPGA's pads and routing. The strobes are not in step with the clock: they come late, but as a clean edge.
    wire zab_p, zdb_p, zdd_p, zsl_p, idb_p, idd_p, lh_p, ll_p;
    wire [7:0] za_b, zah; wire [6:0] zc_b, zc; dly #(8, 0, 1.5, 6.0, 1.0, 3.0) z0 (z_a[23:16], za_b); dly #(8, 1, `I_ZAH) z1 (za_b, zah);
    dly #(7, 0, 6.0, 6.0, 1.5, 1.5) z2 ({z_rst_n, z_as_n, z_uds_n, z_lds_n, z_read, z_doe, z_cfgin_n}, zc_b); dly #(1, 1, `I_ZAS) z3 (zc_b[5], zc[5]); dly #(6, 1, `I_ZC) z4 ({zc_b[6], zc_b[4:0]}, {zc[6], zc[4:0]});
    wire zab_q, zdb_q, zdd_q, zsl_q; dly #(1, 1, `D_ZAB) z5 (zab_p, zab_q); dly #(1, 1, `D_ZDB) z6 (zdb_p, zdb_q); dly #(1, 1, `D_ZDD) z7 (zdd_p, zdd_q); dly #(1, 1, `D_ZSL) z8 (zsl_p, zsl_q);
    dly #(1, 0, 0.3, 0.8, 0.3, 0.6) z9 (zab_q, zab); dly #(1, 0, 0.3, 0.8, 0.3, 0.6) za1 (zdb_q, zdb); dly #(1, 0, 0.3, 0.8, 0.3, 0.6) za2 (zdd_q, zdd); dly #(1, 0, 2.0, 8.5, 1.0, 4.0) za3 (zsl_q, z_slave_n);
    wire [15:0] zf_r = u_br.drive ? u_br.zd_out : 16'bz; wire [15:0] zf, zw, zw1, zw2, zw3, zin, zo1;
    swt #(16, 5.5, 6.6, 2.0, 1.5) zb1 ({z_a[15:1], 1'b0}, ~zab, zw1); swt #(16, 5.5, 6.6, 2.0, 1.5) zb2 (z_do, ~zdb & ~zdd, zw2); dly #(16, 1, `D_ZAD) zb3 (zf_r, zf); dly #(16, 0, 0.3, 1.5, 0.3, 1.0) zb4 (zf, zw3);
    assign zw = zw1, zw = zw2; dly #(16, 0, 1.5, 6.0, 1.0, 3.0) zb5 (zw, zin); wire [15:0] zin2; dly #(16, 1, `I_ZAD) zb6 (zin, zin2); assign zad = u_br.drive ? 16'bz : zin2;
    dly #(16, 0, 1.5, 6.0, 1.0, 3.0) zb7 (zw3, zo1); wire [15:0] zo2; swt #(16, 5.5, 6.6, 2.0, 1.5) zb8 (zo1, ~zdb & zdd, zo2); assign z_di = zo2;
    // ISA
    wire [15:0] if_r = u_br.adoe ? u_br.ado : 16'bz; wire [15:0] ifq, iw_, ir1, ir2, ir3, il_; dly #(16, 1, `D_IAD) x0 (if_r, ifq); dly #(16, 0, 0.3, 1.5, 0.3, 1.0) x1 (ifq, iw_);
    dly #(16, 0, 1.5, 6.0, 1.0, 3.0) x2 (iw_, il_); swt #(16, 5.5, 6.6, 2.0, 1.5) x3 (il_, ~idb & idd, i_dw);
    dly #(16, 0, 1.5, 6.0, 1.0, 3.0) x4 (i_dr, ir1); swt #(16, 5.5, 6.6, 2.0, 1.5) x5 (ir1, ~idb & ~idd, ir2); dly #(16, 1, `I_IAD) x6 (ir2, ir3); assign iad = u_br.adoe ? 16'bz : ir3;
    wire [3:0] ic; dly #(4, 1, `D_IC) x7 ({idb_p, idd_p, lh_p, ll_p}, ic); dly #(4, 0, 0.3, 0.8, 0.3, 0.6) x8 (ic, {idb, idd, lh, ll});
    // 74LVC573 latches: open while LE is high
    reg [24:0] lt; always @* begin if (lh) begin lt[23:16] = iw_[7:0]; lt[24] = iw_[8]; end if (ll) lt[15:0] = iw_; end
    always @* begin i_a = lt[23:0]; i_sbhe_n = lt[24]; end
`else
    assign zad = ~zab ? {z_a[15:1], 1'b0} : 16'bz;
    assign zad = (~zdb & ~zdd) ? z_do : 16'bz;
    assign z_di = (~zdb & zdd) ? zad : 16'hFFFF;
    assign i_dw = (~idb & idd) ? iad : 16'hFFFF;
    assign iad  = (~idb & ~idd) ? i_dr : 16'bz;
    always @(posedge clk) begin if (lh) begin i_a[23:16] <= iad[7:0]; i_sbhe_n <= iad[8]; end if (ll) i_a[15:0] <= iad; end
`endif
    fpga_bridge #(.RESET_CLKS(2000)) u_br (.clk50(clk & bup), .z_rst_n(`PIN(zc[6], z_rst_n)), .z_as_n(`PIN(zc[5], z_as_n)), .z_uds_n(`PIN(zc[4], z_uds_n)), .z_lds_n(`PIN(zc[3], z_lds_n)), .z_read(`PIN(zc[2], z_read)), .z_doe(`PIN(zc[1], z_doe)),
        .z_cfgin_n(`PIN(zc[0], z_cfgin_n)), .z_ah(`PIN(zah, z_a[23:16])), .z_ad(zad), .z_abuf_oe_n(`PIN(zab_p, zab)), .z_dbuf_oe_n(`PIN(zdb_p, zdb)), .z_dbuf_dir(`PIN(zdd_p, zdd)), .z_slave_n(`PIN(zsl_p, z_slave_n)), .z_cfgout_n(z_cfgout_n),
        .int2_drive(z_int2), .led_configured(led), .isa_ad(iad), .isa_le_hi(`PIN(lh_p, lh)), .isa_le_lo(`PIN(ll_p, ll)), .isa_dbuf_oe_n(`PIN(idb_p, idb)), .isa_dbuf_dir(`PIN(idd_p, idd)), .isa_bclk(i_bclk), .isa_bale(i_bale),
        .isa_memr_n(i_memr_n), .isa_memw_n(i_memw_n), .isa_smemr_n(i_smemr_n), .isa_smemw_n(i_smemw_n), .isa_ior_n(i_ior_n), .isa_iow_n(i_iow_n), .isa_refresh_n(i_refresh_n),
        .isa_resetdrv(i_reset), .isa_aen(i_aen), .isa_tc(i_tc), .isa_dack(dk), .isa_iochrdy(i_iochrdy), .isa_memcs16_n(i_memcs16_n), .isa_iocs16_n(i_iocs16_n),
        .sh_ld_n(shl), .sh_clk(shc), .sh_d(sr[23]), .lk_in(l1), .lk_out(l2x), .v_clk(v_clk), .v_d(v_d));
    assign i_dack_n = ~(8'd1 << dk) | 8'h10;                  // 74AHCT138; output 4 is not connected
    reg [23:0] sr; reg shc_d; always @(posedge clk) begin shc_d <= shc; if (~shl) sr <= {i_drq[7:5], jp_vga_n, i_drq[3:0], i_irq[15:14], c_ferr_n, i_irq[12:9], jp_io_n, i_irq[7:3], jp_n, i_irq[0]}; else if (shc & ~shc_d) sr <= {sr[22:0], 1'b0}; end

    // ---- two drivers on one wire would be a short circuit on the board: count them ----
    wire f1 = ~ab & u_cpu.own;                                 // address: buffer and FPGA
    wire f2 = u_cpu.od_oe & ((fitted & ~`PIN(p_soe, soe)) | (~`PIN(p_db, db) & ~`PIN(p_dtc, dtc))); // data: FPGA and SRAM or 486 buffer
    wire f3 = (fitted & ~`PIN(p_soe, soe)) & (~`PIN(p_db, db) & ~`PIN(p_dtc, dtc));                 // data: SRAM and 486 buffer
    wire f4 = c_doe & ~db & dtc;                               // 486 data pins and buffer
    reg zab_d; always @(posedge clk) zab_d <= `PIN(zab_p, zab);            // one clock of nobody driving in between
    wire f5 = (~`PIN(zdb_p, zdb) & ~(`PIN(zab_p, zab) & zab_d)) | (u_br.drive & (~`PIN(zab_p, zab) | (~`PIN(zdb_p, zdb) & ~`PIN(zdd_p, zdd))));
    wire f6 = u_br.adoe & ~`PIN(idb_p, idb) & ~`PIN(idd_p, idd);
    wire f7 = ~c_reset & atc & ~c_float;                       // address: buffer and 486
    wire f8 = ~c_reset & ~atc & c_float & ~c_ads_n;
    reg [7:0] fa8 = 0, fb8 = 0; assign fights = fa8 | fb8;
    always @(posedge u_cpu.clk) fa8 <= fa8 | {f8 === 1'b1, f7 === 1'b1, 1'b0, 1'b0, f4 === 1'b1, f3 === 1'b1, f2 === 1'b1, f1 === 1'b1};
    always @(posedge clk)       fb8 <= fb8 | {2'b00, f6 === 1'b1, f5 === 1'b1, 4'b0000};
endmodule
`default_nettype wire
