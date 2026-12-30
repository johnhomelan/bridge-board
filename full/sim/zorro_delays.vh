    // The Zorro FPGA with delays (delays.v): U16 and U44 in front of it, U17 and U18 both ways, the gates U45-U49, U19 behind it, and the wires to the bridge FPGA.
    // Paths through the FPGA from pin to pin are counted at its inputs (IZ_), so its outputs only add the pad. tools/xo2times.py adds up /SLAVE exactly.
    wire zclk; dly #(1, 2, `Z_SKEW) zk (clk, zclk);
    wire z3o_, zrs_, zas_, zud_, zld_, zd1_, zd0_, zrd_, zdo_, zcf_, zbe_, zfc_, amq, amdq, doq, ddq, slq, cfq, dtq, ciq; wire dtn, cin; wire [6:0] zal_; wire [2:0] zfn_; wire zsq, zbq, zrq;
    wire [7:0] zctl, zctq; dly #(6, 0, 6.0, 6.0, 1.5, 1.5) zc1 ({z_rst_n, z_as_n, z_uds_n, z_lds_n, z_berr_n, z_cfgin_n}, {zctl[7:4], zctl[1:0]}); dly #(1, 0, 4.0, 4.0, 1.0, 1.0) zc7 (z_ds1_n | ~z3_bus, zctl[3]); dly #(1, 0, 5.0, 5.0, 2.5, 2.5) zc8 (z_ds0_n | ~z3_bus, zctl[2]); dly #(8, 2, `IZ_CTL) zc2 (zctl, zctq);
    assign {zrs_, zas_, zud_, zld_, zd1_, zd0_, zbe_, zcf_} = zctq;
    wire zfb; dly #(1, 0, 5.0, 5.0, 1.5, 1.5) zc3 (z_fcs_n | ~z3_bus, zfb); dly #(1, 2, `Z_TREE) zc4 (zfb, zfc_);
    wire [11:0] zad1, zad2; dly #(12, 0, 1.5, 6.0, 1.0, 3.0) zc5 ({z_read, z_doe, z_fc, z_a[7:1]}, zad1); dly #(12, 2, `IZ_BUS) zc6 (zad1, zad2); assign {zrd_, zdo_, zfn_, zal_} = zad2;
    // outputs that go through a gate: A and B, or C. /FCS comes straight from the connector, or from U16
    dly #(4, 2, `DZ_PAD) zo1 ({amo_p, amd_p, dio_p, did_p}, {amq, amdq, doq, ddq}); dly #(4, 2, `DZ_PAD) zo2 ({sl_p, cf_p, dtn, cin}, {slq, cfq, dtq, ciq});
    wire amo_p, amd_p, dio_p, did_p, sl_p, cf_p; wire fcsn = z_fcs_n | ~z3_bus;
    dly #(1, 0, 5.0, 5.0, 1.0, 1.0) zg1 (amq | (zfb & amdq), amo); dly #(1, 0, 5.0, 5.0, 1.0, 1.0) zg2 (doq | (zfb & amdq), dio); dly #(2, 0, 0.8, 0.8, 0.3, 0.3) zg3 ({amdq, ddq}, {amd, did});
    dly #(1, 0, 5.0, 5.0, 1.0, 1.0) zg4 (slq | (fcsn & z3o_), z_slave_n); wire dtg, cig; dly #(2, 0, 11.0, 11.0, 3.0, 3.0) zg5 ({dtq | fcsn, ciq | fcsn}, {dtg, cig}); assign z_dtack = ~dtg, z_cinh = ~cig; dly #(1, 0, 6.0, 6.0, 2.0, 2.0) zg6 (cfq, z_cfgout_n);
    // addresses and data
    wire [15:0] zlA, zlD, zwA1, zwA2, zwA3, zwD1, zwD2, zwD3, ziA, ziD, zdA, zdD, zoA, zoD;
    assign zlA = za_b, zlD = zd_b;
    swt #(16, 5.5, 6.6, 2.0, 1.5) zb1 (zlA, ~amo & ~amd, zwA1); dly #(16, 0, 1.5, 6.0, 1.0, 3.0) zb2 (zwA1, zwA2); dly #(16, 2, `IZ_BUS) zb3 (zwA2, ziA);
    swt #(16, 5.5, 6.6, 2.0, 1.5) zb4 (zlD, ~dio & ~did, zwD1); dly #(16, 0, 1.5, 6.0, 1.0, 3.0) zb5 (zwD1, zwD2); dly #(16, 2, `IZ_BUS) zb6 (zwD2, ziD);
    wire drA = u_z.on3 & u_z.av, drD = u_z.live & u_z.dv; assign za_c = drA ? 16'bz : ziA, zd_c = drD ? 16'bz : ziD;
    dly #(16, 2, `DZ_BUS) zb7 (drA ? u_z.rq[15:0] : 16'bz, zdA); dly #(16, 2, `DZ_BUS) zb8 (drD ? u_z.rq[31:16] : 16'bz, zdD);
    dly #(16, 0, 1.5, 6.0, 1.0, 3.0) zb9 (zdA, zwA3); dly #(16, 0, 1.5, 6.0, 1.0, 3.0) zba (zdD, zwD3);
    swt #(16, 5.5, 6.6, 2.0, 1.5) zbb (zwA3, ~amo & amd, zoA); swt #(16, 5.5, 6.6, 2.0, 1.5) zbc (zwD3, ~dio & did, zoD);
    pullup zp1 [15:0] (zoA); pullup zp2 [15:0] (zoD); assign z_di = zoD, z3_ad = {zoD, zoA};
    // the 25 wires between the two FPGAs
    wire [15:0] zxz, x1a, x1b, x1c, x2a, x2b, x2c; wire [8:0] y1a, y1b;
    dly #(16, 2, `DZ_X) xa (u_z.xoe ? u_z.xo : 16'bz, x1a); dly #(16, 0, 0.3, 1.0, 0.2, 0.7) xb (x1a, x1b); dly #(16, 1, `I_BX) xc (x1b, x1c); assign zx = u_br.u_j.xoe ? 16'bz : x1c;
    dly #(16, 1, `D_BX) xd (u_br.u_j.xoe ? u_br.u_j.rdata : 16'bz, x2a); dly #(16, 0, 0.3, 1.0, 0.2, 0.7) xe (x2a, x2b); dly #(16, 2, `IZ_X) xf (x2b, x2c); assign zxz = u_z.xoe ? 16'bz : x2c;
    wire zs_p, zbusy_p, zrst_p; wire [5:0] zcc_p; dly #(9, 2, `DZ_X) xg ({zs_p, zbusy_p, zrst_p, zcc_p}, y1a); dly #(9, 0, 0.3, 1.0, 0.2, 0.7) xh (y1a, y1b); dly #(9, 1, `I_BX) xi ({y1b}, {zs, zbusy, zrst, zcc});
    fpga_zorro u_z (.clk50(zclk), .z_rst_n(zrs_), .z_as_n(zas_), .z_uds_n(zud_), .z_lds_n(zld_), .z_read(zrd_), .z_doe(zdo_), .z_cfgin_n(zcf_), .z_fcs_n(zfc_), .z_ds1_n(zd1_), .z_ds0_n(zd0_), .z_berr_n(zbe_),
        .z_sense3(z3_bus), .z_fc(zfn_), .z_al(zal_), .z_am(za_c), .z_d(zd_c), .z_slave_n(sl_p), .z_cfgout_n(cf_p), .z_dtack_n(dtn), .z_cinh_n(cin), .z3_on(z3o_), .led(), .am_oe_n(amo_p), .am_out(amd_p), .d_oe_n(dio_p), .d_out(did_p), .jp_z2_n(jp_z2_n), .jp_io_n(jp_io_n),
        .zs(zs_p), .busy(zbusy_p), .zrst(zrst_p), .zc(zcc_p), .zx(zxz));
