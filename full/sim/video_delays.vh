    // The video FPGA with delays (delays.v): its place on the 486's bus, its SRAM, its PLL. TREE: pin to register clock, slow and fast chip.
    // The 486's clock comes over its own resistor and a shorter track, 1 ns before the 486 sees it (tools/si/clk.py): taken off TREE.
    reg pll2 = 0; wire cclk = pll2; wire vck = clk & jp_vga_n; wire hclk_i, vselq, vselt, vok_q, vok_t, p_vsel, vokp; always @(vck) pll2 <= #5 vck;        // stopped when the VGA is off, to save time
    dly #(1, 2, `V_TREE) vh (ck2, hclk_i); dly #(1, 1, `D_VSEL) v0 (p_vsel, vselq); dly #(1, 0, 0.5, 2.0, 0.3, 1.5) v1 (vselq, vselt); dly #(1, 2, `IV_SEL) v2 (vselt, vsel);
    dly #(1, 2, `DV_OK) v3 (vok, vok_q); dly #(1, 0, 0.5, 2.0, 0.3, 1.5) v4 (vok_q, vok_t); dly #(1, 1, `I_VOK) v5 (vok_t, vokp);
    wire [19:2] vla1, vla2, vla1_, vla; wire [3:0] vbe1, vbe2, vlb; wire [1:0] vct; wire [31:0] vld, vlo, vi1, vi2, vi3, vi4, vin, vinp;
    dly #(18, 0, 2.0, 14.1, 1.5, 10.9) va1 (ab_o[17:0], vla1); dly #(18, 0, 0.5, 9.6, 0.5, 8.9) va2 (ao[17:0], vla2); assign vla1_ = vla1, vla1_ = vla2; dly #(18, 2, `IV_LA) va3 (vla1_, vla);
    dly #(4, 0, 2.0, 8.0, 1.5, 4.5) vb1 (bb_o, vbe1); dly #(4, 0, 0.5, 3.5, 0.5, 2.5) vb2 (bo, vbe2); wire [3:0] vbe_; assign vbe_ = vbe1, vbe_ = vbe2; dly #(4, 2, `IV_LA) vb3 (vbe_, vlb); dly #(2, 2, `IV_LA) vb4 ({ci[4], ci[2]}, vct);
    // the data lines, from all who drive them
    dly #(32, 2, `DV_LD) vd1 (u_vid.drv ? u_vid.h_q : 32'bz, vlo);
    dly #(32, 0, 2.5, 8.2, 1.5, 4.5) vd2 (dw, vi1); dly #(32, 0, 0.5, 5.5, 0.5, 5.7) vd3 (dof, vi2); dly #(32, 0, 0.5, 7.0, 0.5, 10.4) vd4 (dsr, vi3); assign vin = vi1, vin = vi2, vin = vi3; dly #(32, 2, `IV_LD) vd5 (vin, vinp); assign vld = u_vid.drv ? 32'bz : vinp;
    wire [31:0] vq1, vw1; dly #(32, 0, 0.5, 7.0, 0.5, 4.3) vd6 (vlo, vq1); assign df_ = vq1; dly #(32, 0, 0.5, 7.2, 0.5, 2.9) vd7 (vlo, vw1); assign db_ = vw1;
    fpga_video u_vid (.clk50(vck), .cclk(cclk), .hclk(hclk_i), .v_sel(vsel), .h_wr(vct[1]), .h_mio(vct[0]), .v_ok(vok), .la(vla), .lbe_n(vlb), .ld(vld),
        .s_a(va), .s_d(vd), .s_we_n(vwe), .s_oe_n(voe), .s_be_n(vbe), .p_d(p_d), .p_ctl(p_ctl), .p_clk(p_clk), .p_lreq(p_lreq));
    // its SRAM, tracks of up to 40 mm
    wire [18:0] vaq, vat; wire [1:0] vbq, vbt; wire voq, vot, vwq, vwt; wire [15:0] vdq, vdt, vso, vsp, vsi; wire vsw; wire [18:0] vsa; wire [15:0] vsd; wire [1:0] vsb;
    dly #(21, 2, `DV_A) vs0 ({va, vbe}, {vaq, vbq}); dly #(21, 0, 0.3, 1.5, 0.3, 1.0) vs1 ({vaq, vbq}, {vat, vbt}); wire voe_; assign #0.002 voe_ = voe;     // (a register set twice in one step gives a pulse of no length)
    dly #(1, 2, `DV_OE) vs2 (voe_, voq); dly #(1, 0, 1.0, 1.0, 0.5, 0.5) vs3 (voq, vot);
    dly #(1, 2, `DV_WE) vs4 (vwe, vwq); dly #(1, 0, 1.0, 1.0, 0.5, 0.5) vs5 (vwq, vwt);
    dly #(16, 2, `DV_D) vs6 (u_vid.s_doe ? u_vid.s_do : 16'bz, vdq); dly #(16, 0, 0.3, 1.5, 0.3, 1.0) vs7 (vdq, vdt);
    sram16_t u_vs (.a(vat), .be_n(vbt), .oe_n(vot), .we_n(vwt), .di(vdt), .do_(vso), .mem(vram[vat]), .wr(vsw), .wa(vsa), .wd(vsd), .wbe(vsb));
    dly #(16, 0, 0.3, 1.5, 0.3, 1.0) vs8 (vso, vsp); dly #(16, 2, `IV_D) vs9 (vsp, vsi); assign vd = u_vid.s_doe ? 16'bz : vsi;
    always @(posedge vsw) begin if (vsb[0]) vram[vsa][7:0] <= vsd[7:0]; if (vsb[1]) vram[vsa][15:8] <= vsd[15:8]; end
