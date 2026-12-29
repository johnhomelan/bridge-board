// Bridge FPGA: the Amiga side (Janus board on Zorro II) and the ISA bus, serving the CPU FPGA.
//
// A15-A1 and D15-D0 of the Zorro bus share pins. The address buffer is on between cycles; once /AS
// has been seen twice the address is held here, the buffer goes off and a clock later the data
// buffer may go on. A23-A16 have their own pins, so /SLAVE does not wait for any of this.
`default_nettype none
module fpga_bridge #(parameter RESET_CLKS = 50000) (
    input  wire        clk50,
    input  wire        z_rst_n, z_as_n, z_uds_n, z_lds_n, z_read, z_doe, z_cfgin_n,
    input  wire [23:16] z_ah,
    inout  wire [15:0] z_ad,
    output wire        z_abuf_oe_n, z_dbuf_oe_n, z_dbuf_dir, z_slave_n, z_cfgout_n, int2_drive,
    output wire        led_configured,
    inout  wire [15:0] isa_ad,
    output wire        isa_le_hi, isa_le_lo, isa_dbuf_oe_n, isa_dbuf_dir,
    output wire        isa_bclk, isa_bale, isa_memr_n, isa_memw_n, isa_smemr_n, isa_smemw_n, isa_ior_n, isa_iow_n,
    output wire        isa_refresh_n, isa_resetdrv, isa_aen, isa_tc, output wire [2:0] isa_dack,
    input  wire        isa_iochrdy, isa_memcs16_n, isa_iocs16_n,
    output wire        sh_ld_n, sh_clk, input wire sh_d,
    input  wire [5:0]  lk_in, output wire [5:0] lk_out,
    output wire        v_clk, output wire [1:0] v_d          // picture data for the Pico 2, see vga.v
);
    wire clk = clk50;
    reg [7:0] por = 0; always @(posedge clk) if (~&por) por <= por + 1'b1;
    wire rst = ~&por;

    // ---- Zorro pins ----
    reg [1:0] as_s = 0; reg aoff = 0, dph = 0; reg [15:1] aq = 0;
    always @(posedge clk) begin
        as_s <= {as_s[0], ~z_as_n};
        aoff <= as_s[1];                                    // address buffer off
        dph  <= aoff & as_s[1];                             // data phase, one clock later
        if (~as_s[1]) aq <= z_ad[15:1];
    end
    wire [15:0] zd_out; wire zd_oe, sel;
    wire dgo = dph & ~z_as_n;
    wire drive = zd_oe & dgo;
    assign z_ad = drive ? zd_out : 16'hzzzz;
    assign z_abuf_oe_n = aoff | dph;
    assign z_dbuf_dir  = drive;
    assign z_dbuf_oe_n = ~(dgo & sel & (~z_read | drive));
    (* keep *) wire sel_k = sel;
    assign z_slave_n = ~(sel_k & ~z_as_n);
    wire wait_w = ~z_read & ~dph;                           // a write starts only once its data can be seen

    // ---- shared memory ----
    wire [1:0] pc_we; reg [16:1] pa; reg [15:0] pd; wire [15:0] pq; reg [7:0] evt; reg [1:0] pbe; reg pwe;
    wire ready, pc_reset, i3, i7, kstb, buf_a0; wire [7:0] kd, mode; wire u0, u1, u2; wire [1:0] u3; wire sl_u;
    wire am_we; wire [16:1] am_a; wire [1:0] am_be; wire [15:0] am_d;
    assign pc_we = pwe ? pbe : 2'b00;
    z2_janus u_j (.clk(clk), .z_rst_n(z_rst_n), .z_as_n(z_as_n), .z_uds_n(z_uds_n | wait_w), .z_lds_n(z_lds_n | wait_w),
        .z_read(z_read), .z_doe(z_doe), .z_cfgin_n(z_cfgin_n), .z_a({z_ah, aq}), .z_d_in(z_ad), .z_d_out(zd_out), .z_d_oe(zd_oe),
        .z_slave_n(sl_u), .z_cfgout_n(z_cfgout_n), .z_sel(sel), .z_int2(int2_drive), .io_space(io_s), .pc_we(pc_we), .pc_addr(pa), .pc_d(pd), .pc_q(pq),
        .pc_evt(evt), .pc_ready(ready), .pc_reset(pc_reset), .irq3_req(i3), .irq7_req(i7), .kbd_stb(kstb), .kbd_data(kd), .mode(mode),
        .buf_at_a0000(buf_a0), .default_mda(u0), .speaker_on(u1), .drive_to_pc(u2), .flipper(u3), .am_we(am_we), .am_a(am_a), .am_be(am_be), .am_d(am_d));
    assign led_configured = ~z_cfgout_n;

    // ---- requests from the CPU FPGA, done one at a time and in order. Writes to the shared memory may queue up (op 8, at most 8 of them) ----
    wire rx_v; wire [52:0] rx_d; reg [52:0] rq [0:15]; reg [4:0] rqw = 0, rqr = 0; wire [52:0] rd = rq[rqr[3:0]]; wire rv; reg tv; reg [22:0] td; wire trdy;
    link_rx #(9) u_rx (.clk(clk), .rst(rst), .pin(lk_in), .valid(rx_v), .data(rx_d));
    always @(posedge clk) if (rst) begin rqw <= 0; rqr <= 0; end else begin if (rx_v & (rx_d[52:49] != 10)) begin rq[rqw[3:0]] <= rx_d; rqw <= rqw + 1'b1; end if (rv) rqr <= rqr + 1'b1; end
    link_tx #(4) u_tx (.clk(clk), .rst(rst), .valid(tv), .data(td), .ready(trdy), .pin(lk_out));
    wire [3:0] op = rd[52:49]; wire [23:0] ra = rd[48:25]; wire [1:0] rb = rd[24:23]; wire [15:0] rw = rd[22:7]; wire [3:0] re = rd[6:3];
    reg req, m_we, m_io, m_dma, m_tc; reg [2:0] m_ch; reg [23:0] m_a; reg [1:0] m_be; reg [15:0] m_d; wire m_done; wire [15:0] m_q; wire tmo;
    reg [2:0] sh; reg [1:0] lkr; reg pww, wlk, clob; reg p_resp, p_wait; reg [15:0] r_q; reg restart;
    wire [7:0] drq_r; wire v_on = drq_r[4]; wire [7:0] drq = drq_r & 8'hEF; wire drq_new; wire [15:0] irq; reg [7:0] drq_l; reg [15:0] irq_l; reg p_drq, p_irq, p_key, p_am3, p_am7, p_st; reg [7:0] key; reg [15:0] tick; reg [9:0] st_l;
    // The jumpers sit on inputs of the shift registers that no ISA line needs: IRQ1 and IRQ2 are speed
    // jumpers A and B, IRQ8 asks the Amiga for I/O space (not cached), DRQ4 turns the VGA off. Low when fitted.
    wire seen; wire [1:0] jp_s = seen ? ~irq[2:1] : 2'b00; wire io_s = seen & ~irq[8];
    wire [9:0] st_now = {ready, pc_reset, buf_a0, mode[6:0]};

    // ---- the CPU FPGA's copy of the shared memory ----
    // The memory here is the only real one. Whatever is written to it, by either side, is also said to the CPU FPGA, in the same order, and before anything
    // that may tell the PC to look: answers, interrupts. The first 16 KB, where Janus keeps its locks and lists, and the I/O page are left out: the 486
    // always comes here for those. When the CPU FPGA wakes up, and after a reset of the Amiga, it is told all there is.
    function copied(input [16:1] a); copied = (a[16:14] != 0) & ~(&a[16:13]); endfunction
    reg [34:0] eq [0:15]; reg [4:0] eqw, eqr; wire [4:0] eqn = eqw - eqr; wire [34:0] eh = eq[eqr[3:0]];     // from the PC, bytes, address, data
    reg eh_am, eh_pc, pps, sent_a; reg [34:0] am_e, pc_e; reg [16:1] ea; reg e_new;                              // ea: the address that the CPU FPGA expects next
    reg all, all_done; reg [16:1] rfa; reg [1:0] rsh; reg rdirty; reg rdy_l; reg [16:1] lka;
    wire e_idle = (eqn == 0) & ~eh_am & ~eh_pc & ~pwe;                                                           // all said
    wire rpush = rsh[1] & ~rdirty & ~eh_am & ~eh_pc & ~(am_we && am_a == rfa);
    assign rv = (rqw != rqr) & ~pww & (lkr == 0) & (sh == 0) & (rsh == 0) & ~pwe & ~req & ~p_wait & ~p_resp & (eqn < 8);
    always @(posedge clk)
        if (rst) begin eqw <= 0; eh_am <= 0; eh_pc <= 0; am_e <= 0; pc_e <= 0; end
        else begin
            if (am_we & copied(am_a)) begin eh_am <= 1; am_e <= {1'b0, am_be, am_a, am_d}; end else eh_am <= 0;
            if (pwe & (copied(pa) | pps)) begin eh_pc <= 1; pc_e <= {pps, pbe, pa, pd}; end else if (~eh_am) eh_pc <= 0;
            if (eh_am | eh_pc | rpush) begin eq[eqw[3:0]] <= eh_am ? am_e : eh_pc ? pc_e : {3'b011, rfa, pq}; eqw <= eqw + 1'b1; end
        end

    always @(posedge clk)
        if (rst) begin
            eqr <= 0; pps <= 0; sent_a <= 0; ea <= 0; e_new <= 1; all <= 0; all_done <= 0; rfa <= 0; rsh <= 0; rdirty <= 0; rdy_l <= 0; lka <= 0;
            req <= 0; m_we <= 0; m_io <= 0; m_dma <= 0; m_tc <= 0; m_ch <= 0; m_a <= 0; m_be <= 0; m_d <= 0; sh <= 0; lkr <= 0; pww <= 0; wlk <= 0; clob <= 0; p_resp <= 0; p_wait <= 0; r_q <= 0; restart <= 0;
            pa <= 0; pd <= 0; pbe <= 0; pwe <= 0; evt <= 0; tv <= 0; td <= 0; drq_l <= 0; irq_l <= 0; p_drq <= 0; p_irq <= 0; p_key <= 0; p_am3 <= 0; p_am7 <= 0; p_st <= 1; key <= 0; tick <= 0; st_l <= 0;
        end else begin
            pwe <= 0; evt <= 0; restart <= 0; sh <= {sh[1:0], 1'b0};
            if (rv) case (op)
                0, 1, 2, 3: begin req <= 1; m_dma <= 0; m_we <= op[0]; m_io <= op[1]; m_a <= ra; m_be <= rb; m_d <= rw; m_tc <= 0; end
                4: if (re == 9) begin lkr <= 2'b01; pbe <= rb; pa <= ra[16:1]; lka <= ra[16:1]; pps <= 0; end else begin pa <= ra[16:1]; sh[0] <= 1; end
                5, 8: begin pd <= rw; pbe <= rb; pww <= 1; pps <= op[3]; wlk <= (re == 9) & (lka == ra[16:1]); pa <= ra[16:1]; if (re != 0 && re != 9) evt[re - 1] <= 1; end   // 8: no answer, but the copy
                6, 7: begin req <= 1; m_dma <= 1; m_we <= op[0]; m_io <= 0; m_be <= 2'b11; m_ch <= ra[2:0]; m_d <= rw; m_tc <= rd[6]; end
                9: if (re != 0) evt[re - 1] <= 1;                // 10 is a word for the Pico, below
                11: begin all <= 1; e_new <= 1; rfa <= 16'h2000; end           // the CPU FPGA has woken up
                default: ;
            endcase
            // Locks. Janus shares bytes that either side takes by a read and a write nobody may come between: TAS on the Amiga, one /AS for both;
            // XCHG on the 486, two cycles with LOCK#. The Amiga cannot be held up, so the 486 gives way:
            // - its locked read waits for the end of a cycle of the Amiga's, then leaves FF ("taken") behind until its write comes;
            // - its locked write is dropped if the Amiga has written there meanwhile (a lock given back must stay free);
            // - no write of its goes into the middle of a cycle of the Amiga's on the same word, which may be a TAS.
            // An Amiga cycle that begins now reaches the memory at least a clock after this.
            if (am_we && am_a == lka) clob <= 1;
            if (lkr[0]) lkr <= 2'b10;                        // the memory reads
            if (lkr[1] & ~as_s[0]) begin lkr <= 0; pwe <= 1; pd <= 16'hFFFF; r_q <= pq; p_resp <= 1; clob <= 0; end
            if (pww & (~as_s[0] | (dph & am_a != pa))) begin pww <= 0; pwe <= ~(wlk & clob); wlk <= 0; p_resp <= ~pps; end
            if (sh[1]) begin r_q <= pq; p_resp <= 1; end
            // telling it all: a word whenever there is nothing else to do; again if the Amiga writes there just now
            rdy_l <= ready; if (ready & ~rdy_l) begin all <= 1; rfa <= 16'h2000; end
            rsh <= {rsh[0], 1'b0}; if (rsh != 0 && am_we && am_a == rfa) rdirty <= 1;
            if (all & ready & rdy_l & (rsh == 0) & e_idle & (rqw == rqr) & ~pww & (lkr == 0) & (sh == 0) & ~p_resp & ~(am_we && am_a == rfa)) begin pa <= rfa; rsh <= 1; rdirty <= 0; end
            if (rpush) begin rfa <= rfa + 1'b1; if (rfa == 16'hEFFF) begin all <= 0; all_done <= 1; end end
            if (~ready) begin all_done <= 0; rsh <= 0; end
            if (m_done) begin
                req <= 0; r_q <= tmo ? 16'hFFFF : m_q;
                if (m_dma) begin restart <= 1; p_wait <= 1; end    // answer once DRQ has been read again
                else p_resp <= 1;
            end
            if (drq_new & ~restart) begin
                if (drq != drq_l | p_wait) p_drq <= 1;
                if (p_wait) begin p_wait <= 0; p_resp <= 1; end
            end
            if (irq != irq_l) p_irq <= 1;
            if (kstb) begin p_key <= 1; key <= kd; end
            if (i3) p_am3 <= 1; if (i7) p_am7 <= 1;
            tick <= tick + 1'b1; if (&tick | (st_now != st_l)) p_st <= 1;
            if (tick == 16'h4000) begin p_irq <= 1; p_drq <= 1; end     // said again every 1.3 ms, well after the status: the CPU FPGA may have been asleep when a line moved
            // ---- one packet at a time; DRQ goes ahead of the answer that lets the next transfer start ----
            if (tv & trdy) tv <= 0;
            else if (~tv & trdy) begin
                if (p_drq)       begin tv <= 1; td <= {3'd3, 12'd0, drq};  drq_l <= drq; p_drq <= 0; end
                else if (eqn != 0) begin                         // said as address and data, or data alone if it is the word after the last one
                    tv <= 1;
                    if (sent_a | (~e_new & eh[33:32] == 2'b11 & eh[31:16] == ea)) begin td <= {3'd0, 3'd0, eh[34], eh[15:0]}; ea <= eh[31:16] + 1'b1; sent_a <= 0; eqr <= eqr + 1'b1; end
                    else begin td <= {3'd7, eh[33:32], 2'b00, eh[31:16]}; sent_a <= 1; e_new <= 0; end
                end
                else if (~e_idle) ;
                else if (all_done) begin tv <= 1; td <= {3'd7, 4'b0001, 16'd0}; all_done <= 0; e_new <= 1; end
                else if (p_resp) begin tv <= 1; td <= {3'd1, 4'd0, r_q};   p_resp <= 0; end
                else if (p_irq)  begin tv <= 1; td <= {3'd2, 4'd0, irq & 16'hFEF9};   irq_l <= irq; p_irq <= 0; end
                else if (p_st & seen) begin tv <= 1; td <= {3'd5, 4'hA, 3'd0, v_on, jp_s, st_now[9:8], st_now[7:0]}; st_l <= st_now; p_st <= 0; end
                else if (p_key)  begin tv <= 1; td <= {3'd4, 12'd0, key};  p_key <= kstb; end
                else if (p_am3 | p_am7) begin tv <= 1; td <= {3'd6, 18'd0, p_am7, p_am3}; p_am3 <= i3; p_am7 <= i7; end
            end
        end

    vga_tx u_vt (.clk(clk), .rst(rst), .we(rx_v & (rx_d[52:49] == 10)), .d({rx_d[48:25], rx_d[14:7]}), .v_clk(v_clk), .v_d(v_d));

    // ---- ISA bus ----
    wire [15:0] ado; wire adoe, w16u, bru;
    assign isa_ad = adoe ? ado : 16'hzzzz;
    isa_master #(.RESET_CLKS(RESET_CLKS)) u_m (.clk(clk), .rst(rst), .req(req), .we(m_we), .io(m_io), .addr(m_a), .be(m_be),
        .wdata(m_d), .rdata(m_q), .done(m_done), .timeout(tmo), .was16(w16u), .dma(m_dma), .dma_ch(m_ch), .dma_tc(m_tc), .refresh_en(1'b1), .reset_cmd(pc_reset),
        .busy_reset(bru), .ad_in(isa_ad), .ad_out(ado), .ad_oe(adoe), .le_hi(isa_le_hi), .le_lo(isa_le_lo),
        .dbuf_oe_n(isa_dbuf_oe_n), .dbuf_to_isa(isa_dbuf_dir), .bclk(isa_bclk), .bale(isa_bale), .memr_n(isa_memr_n), .memw_n(isa_memw_n),
        .smemr_n(isa_smemr_n), .smemw_n(isa_smemw_n), .ior_n(isa_ior_n), .iow_n(isa_iow_n), .refresh_n(isa_refresh_n), .resetdrv(isa_resetdrv),
        .aen(isa_aen), .tc(isa_tc), .dack(isa_dack), .iochrdy(isa_iochrdy), .memcs16_n(isa_memcs16_n), .iocs16_n(isa_iocs16_n));
    wire [15:0] irq_raw; assign irq = irq_raw ^ 16'h0001;     // IOCHCK# is active low
    isa_scan u_s (.clk(clk), .rst(rst), .restart(restart), .sh_ld_n(sh_ld_n), .sh_clk(sh_clk), .sh_d(sh_d), .drq(drq_r), .drq_new(drq_new), .irq(irq_raw), .seen(seen));
endmodule
`default_nettype wire
