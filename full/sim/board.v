// The full card as wired: both FPGAs, bus buffers, SRAM, flash, ISA latches and shift registers.
// The 486, the Amiga and the ISA cards are driven by the test bench.
`default_nettype none
module board #(parameter ROM_BYTES = 262144, parameter BANKS = 1, parameter TC = 0, parameter TB = 0) (
    input  wire        clk, input wire [1:0] jp_n, input wire jp_io_n, jp_vga_n, output wire ck2,
    // 486 pins
    output wire        c_reset, c_boff_n, c_brdy_n, c_ken_n, c_eads_n, c_a20m_n, c_intr, c_nmi, input wire c_float, c_ads_n, c_wr, c_dc, c_mio, c_blast_n, c_ferr_n,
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
    reg [5:0] nz; always @(posedge clk) nz <= $random; wire [5:0] l1 = cup ? l1x : 6'b000111, l2 = bup ? l2x : {2'b11, nz[3:0]};
    // 486 buffers. 
    assign la    = ab ? 23'bz : c_a[24:2];
    assign lbe_n = ab ? 4'bz  : c_be_n;
    assign ld    = (~db & ~dtc) ? c_do : 32'bz;
    assign c_di  = (~db & dtc) ? ld : 32'hDEADBEEF;
    assign c_ia = (~c_reset & atc) ? {7'd0, la[24:4]} : 28'h5555555;
    fpga_cpu #(.ROM_BYTES(ROM_BYTES)) u_cpu (.clk50(clk & cup), .cpu_clk(ck2), .cpu_reset(c_reset), .cpu_boff_n(c_boff_n), .cpu_brdy_n(c_brdy_n), .cpu_ken_n(c_ken_n), .cpu_eads_n(c_eads_n), .cpu_a20m_n(c_a20m_n), .cpu_intr(c_intr), .cpu_nmi(c_nmi),
        .cpu_ads_n(c_ads_n), .cpu_wr(c_wr), .cpu_dc(c_dc), .cpu_mio(c_mio), .cpu_a31(c_a[31]), .cpu_blast_n(c_blast_n), .la(la), .lbe_n(lbe_n), .ld(ld),
        .abuf_to_cpu(atc), .dbuf_oe_n(db), .dbuf_to_cpu(dtc), .sr_oe_n(soe), .sr_we_n(swe),
        .fl_cs_n(fcs), .fl_sck(fsck), .fl_si(fsi), .fl_so(fso), .lk_out(l1x), .lk_in(l2), .speaker(speaker));
    assign post = u_cpu.post;

    // ---- SRAM, BANKS x 8 MB, written as WE# goes high ----
    reg [31:0] ram [0:2097152*BANKS-1] /*verilator public*/;
    wire [22:0] ra = la[24:2]; wire fitted = ({1'b0, la[24:23]} < BANKS);
    pullup pu [31:0] (ld);                                     // an empty bank reads as nothing in particular
    assign ld = (fitted & ~soe & swe) ? ram[ra] : 32'bz;
    // (the simulation takes the write at the falling clock edge that ends the pulse)
    always @(negedge u_cpu.clk) if (fitted & (u_cpu.we_p ^ u_cpu.we_n)) begin
        if (~lbe_n[0]) ram[ra][7:0] <= ld[7:0];     if (~lbe_n[1]) ram[ra][15:8] <= ld[15:8];
        if (~lbe_n[2]) ram[ra][23:16] <= ld[23:16]; if (~lbe_n[3]) ram[ra][31:24] <= ld[31:24];
    end

    // ---- BIOS flash: read command only, from 200000 ----
    reg [7:0] flash [0:262147] /*verilator public*/; reg [5:0] fc; reg [31:0] fcmd; reg [21:0] fb;
    wire [18:0] fa = fb[21:3]; initial begin fc = 0; fb = 0; fso = 0; end
    always @(posedge fsck or posedge fcs) if (fcs) fc <= 0; else if (fc != 32) begin fc <= fc + 1'b1; fcmd <= {fcmd[30:0], fsi}; end
    always @(negedge fsck or posedge fcs) if (fcs) begin fb <= 0; end else if (fc >= 32) begin fso <= flash[fa][7 - fb[2:0]]; fb <= fb + 1'b1; end

    // ---- bridge FPGA ----
    wire [15:0] zad, iad; wire zab, zdb, zdd, lh, ll, idb, idd, shl, shc, led; wire [2:0] dk;
    assign zad = ~zab ? {z_a[15:1], 1'b0} : 16'bz;
    assign zad = (~zdb & ~zdd) ? z_do : 16'bz;
    assign z_di = (~zdb & zdd) ? zad : 16'hFFFF;
    fpga_bridge #(.RESET_CLKS(2000)) u_br (.clk50(clk & bup), .z_rst_n(z_rst_n), .z_as_n(z_as_n), .z_uds_n(z_uds_n), .z_lds_n(z_lds_n), .z_read(z_read), .z_doe(z_doe),
        .z_cfgin_n(z_cfgin_n), .z_ah(z_a[23:16]), .z_ad(zad), .z_abuf_oe_n(zab), .z_dbuf_oe_n(zdb), .z_dbuf_dir(zdd), .z_slave_n(z_slave_n), .z_cfgout_n(z_cfgout_n),
        .int2_drive(z_int2), .led_configured(led), .isa_ad(iad), .isa_le_hi(lh), .isa_le_lo(ll), .isa_dbuf_oe_n(idb), .isa_dbuf_dir(idd), .isa_bclk(i_bclk), .isa_bale(i_bale),
        .isa_memr_n(i_memr_n), .isa_memw_n(i_memw_n), .isa_smemr_n(i_smemr_n), .isa_smemw_n(i_smemw_n), .isa_ior_n(i_ior_n), .isa_iow_n(i_iow_n), .isa_refresh_n(i_refresh_n),
        .isa_resetdrv(i_reset), .isa_aen(i_aen), .isa_tc(i_tc), .isa_dack(dk), .isa_iochrdy(i_iochrdy), .isa_memcs16_n(i_memcs16_n), .isa_iocs16_n(i_iocs16_n),
        .sh_ld_n(shl), .sh_clk(shc), .sh_d(sr[23]), .lk_in(l1), .lk_out(l2x), .v_clk(v_clk), .v_d(v_d));
    assign i_dack_n = ~(8'd1 << dk) | 8'h10;                  // 74AHCT138; output 4 is not connected
    assign i_dw = (~idb & idd) ? iad : 16'hFFFF;
    assign iad  = (~idb & ~idd) ? i_dr : 16'bz;
    always @(posedge clk) begin if (lh) begin i_a[23:16] <= iad[7:0]; i_sbhe_n <= iad[8]; end if (ll) i_a[15:0] <= iad; end
    reg [23:0] sr; reg shc_d; always @(posedge clk) begin shc_d <= shc; if (~shl) sr <= {i_drq[7:5], jp_vga_n, i_drq[3:0], i_irq[15:14], c_ferr_n, i_irq[12:9], jp_io_n, i_irq[7:3], jp_n, i_irq[0]}; else if (shc & ~shc_d) sr <= {sr[22:0], 1'b0}; end

    // ---- two drivers on one wire would be a short circuit on the board: count them ----
    wire f1 = ~ab & u_cpu.own;                                 // address: buffer and FPGA
    wire f2 = u_cpu.od_oe & ((fitted & ~soe) | (~db & ~dtc)); // data: FPGA and SRAM or 486 buffer
    wire f3 = (fitted & ~soe) & (~db & ~dtc);                 // data: SRAM and 486 buffer
    wire f4 = c_doe & ~db & dtc;                               // 486 data pins and buffer
    reg zab_d; always @(posedge clk) zab_d <= zab;            // one clock of nobody driving in between
    wire f5 = (~zdb & ~(zab & zab_d)) | (u_br.drive & (~zab | (~zdb & ~zdd)));
    wire f6 = u_br.adoe & ~idb & ~idd;
    wire f7 = ~c_reset & atc & ~c_float;                       // address: buffer and 486
    wire f8 = ~c_reset & ~atc & c_float & ~c_ads_n;
    reg [7:0] fa8 = 0, fb8 = 0; assign fights = fa8 | fb8;
    always @(posedge u_cpu.clk) fa8 <= fa8 | {f8 === 1'b1, f7 === 1'b1, 1'b0, 1'b0, f4 === 1'b1, f3 === 1'b1, f2 === 1'b1, f1 === 1'b1};
    always @(posedge clk)       fb8 <= fb8 | {2'b00, f6 === 1'b1, f5 === 1'b1, 4'b0000};
endmodule
`default_nettype wire
