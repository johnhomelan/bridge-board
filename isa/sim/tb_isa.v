// Whole-card test: 68000 cycles in, model ISA cards out, through the board's latches, buffers and shift registers.
`timescale 1ns/1ps
module tb;
    localparam H = 70.5;
    reg clk = 0; always #10 clk = ~clk;
    reg rst_n = 0, as_n = 1, uds_n = 1, lds_n = 1, rd = 1, doe = 0, cfgin_n = 0; reg [23:1] a = 23'h7FFFFF; reg [15:0] dw = 0; reg drv = 0;
    wire [15:0] zd; assign zd = drv ? dw : 16'hzzzz;
    wire slave_n, cfgout_n, int2, xlow, zdir, zoe_n, led1, led2;
    wire [15:0] ad; wire le_hi, le_lo, dbo_n, dbd, bclk, bale, mr, mw, smr, smw, ior, iow, rfsh, rdrv; wire ld_n, sck;
    reg [15:0] irqs = 16'h0001;                    // bit 0 is IOCHCK#
    integer errs = 0, checks = 0, i;

    // ---- the board ----
    reg [15:0] sa; reg [8:0] hi;
    always @* if (le_lo) sa = #5 ad; always @* if (le_hi) hi = #5 ad[8:0];
    wire [23:0] A = {hi[7:0], sa}; wire bhe_n = hi[8];
    tri1 [15:0] sd; tri1 chrdy, m16_n, io16_n;
    assign #5 sd = (~dbo_n &  dbd) ? ad : 16'hzzzz;
    assign #5 ad = (~dbo_n & ~dbd) ? sd : 16'hzzzz;
    reg [15:0] sr; always @(posedge sck or negedge ld_n) if (!ld_n) sr <= irqs; else sr <= {sr[14:0], 1'b0};
    always @(irqs) if (!ld_n) sr = irqs;
    wire irq_d = sr[15];

    isa_proto_top #(.RESET_CLKS(1500)) dut (.clk50(clk), .z_rst_n(rst_n), .z_as_n(as_n), .z_uds_n(uds_n), .z_lds_n(lds_n), .z_read(rd), .z_doe(doe),
        .z_cfgin_n(cfgin_n), .z_a(a), .z_d(zd), .z_dbuf_oe_n(zoe_n), .z_dbuf_dir(zdir), .z_slave_n(slave_n), .z_cfgout_n(cfgout_n),
        .int2_drive(int2), .xrdy_drive(xlow), .led_configured(led1), .led_isa(led2), .isa_ad(ad), .isa_le_hi(le_hi), .isa_le_lo(le_lo),
        .isa_dbuf_oe_n(dbo_n), .isa_dbuf_dir(dbd), .isa_bclk(bclk), .isa_bale(bale), .isa_memr_n(mr), .isa_memw_n(mw), .isa_smemr_n(smr),
        .isa_smemw_n(smw), .isa_ior_n(ior), .isa_iow_n(iow), .isa_refresh_n(rfsh), .isa_resetdrv(rdrv), .isa_iochrdy(chrdy),
        .isa_memcs16_n(m16_n), .isa_iocs16_n(io16_n), .irq_ld_n(ld_n), .irq_clk(sck), .irq_d(irq_d));

    // ---- cards. 8-bit ones only ever touch SD7-0 ----
    reg [7:0] m8 [0:32767];  wire s8  = A[19:15] == 5'b11010;                       // D0000, 8-bit, on SMEMR#/SMEMW#
    assign #150 sd[7:0] = (s8 & ~smr & rfsh) ? m8[A[14:0]] : 8'hzz;
    always @(posedge smw) if (s8) m8[A[14:0]] <= sd[7:0];
    reg [15:0] m16 [0:65535]; wire s16 = A[23:17] == 7'h70;                         // E00000, 16-bit
    assign #60 m16_n = s16 ? 1'b0 : 1'bz;
    assign #100 sd[7:0]  = (s16 & ~mr & rfsh & ~A[0])  ? m16[A[16:1]][7:0]  : 8'hzz;
    assign #100 sd[15:8] = (s16 & ~mr & rfsh & ~bhe_n) ? m16[A[16:1]][15:8] : 8'hzz;
    always @(posedge mw) if (s16) begin if (~A[0]) m16[A[16:1]][7:0] <= sd[7:0]; if (~bhe_n) m16[A[16:1]][15:8] <= sd[15:8]; end
    reg [7:0] p8 [0:7];  wire q8 = A[15:3] == 13'h060;                              // ports 300-307, 8-bit, slow data
    assign #200 sd[7:0] = (q8 & ~ior) ? p8[A[2:0]] : 8'hzz;
    always @(posedge iow) if (q8) p8[A[2:0]] <= sd[7:0];
    reg [15:0] p16 [0:7]; wire q16 = A[15:4] == 12'h032;                            // ports 320-32F, 16-bit
    assign #80 io16_n = q16 ? 1'b0 : 1'bz;
    assign #60 sd = (q16 & ~ior) ? p16[A[3:1]] : 16'hzzzz;
    always @(posedge iow) if (q16) begin if (~A[0]) p16[A[3:1]][7:0] <= sd[7:0]; if (~bhe_n) p16[A[3:1]][15:8] <= sd[15:8]; end
    reg slow = 0; assign chrdy = slow ? 1'b0 : 1'bz;                                // 340 waits 3 us, 348 waits for ever
    reg late = 0; assign sd[7:0] = (late & ~ior) ? 8'h77 : 8'hzz;
    always @(negedge ior) if (A[15:0] == 16'h340) begin #70 slow = 1; #3000 late = 1; #30 slow = 0; end else if (A[15:0] == 16'h348) begin #70 slow = 1; end
    always @(posedge ior) begin late = 0; slow = 0; end
    realtime t_rdy = 0; always @(negedge slow) t_rdy = $realtime;
    always @(posedge ior) if ($realtime - t_rdy < 125 && A[15:0] == 16'h340) bad("strobe ended under one BCLK after ready");

    // ---- bus rules, from the PC/104 (ISA) timing tables, driver side ----
    task bad(input [399:0] s); begin errs = errs + 1; $display("FAIL %0t %0s", $time, s); end endtask
    wire [5:0] st = ~{mr, mw, ior, iow, smr, smw}; wire cmd = |st; wire isio = ~(ior & iow);
    realtime t_a, t_f, t_r = 0, t_bale, t_sd, wmin8 = 1e9, w16max = 0; integer n_rf = 0, n_cyc = 0; reg live = 0;
    always @(A or bhe_n) begin t_a = $realtime; if (live && cmd) bad("address moved during a strobe"); if (live && $realtime - t_r < 53) bad("address hold under 53 ns"); end
    always @(posedge bale) t_bale = $realtime;
    always @(negedge bale) if (live) begin if ($realtime - t_bale < 59.9) bad("BALE under 60 ns"); if ($realtime - t_a < 111) bad("address setup to BALE under 111 ns"); end
    always @(sd) t_sd = $realtime;
    always @(posedge cmd) if (live) begin
        t_f = $realtime; if ($realtime - t_r < (isio ? 170 : 90)) bad("strobes too close together"); n_cyc = n_cyc + 1;
        if ((mr + mw + ior + iow) != 3) bad("not exactly one strobe"); if (isio && (~smr | ~smw)) bad("memory strobe in an I/O cycle");
        if (~(mw & iow) && (dbo_n || !dbd)) bad("no write data"); end
    reg [1:0] was; always @* if (cmd) was = {~m16_n & ~isio | ~io16_n & isio, ~rfsh};
    reg wcy = 0; always @(posedge cmd) #1 wcy = ~mw | ~iow;
    always @(negedge cmd) if (live) begin t_r = $realtime;
        if (was[0]) n_rf = n_rf + 1; else if (was[1]) begin if ($realtime - t_f < 159) bad("16-bit strobe short"); if ($realtime-t_f > w16max && $realtime-t_f < 900) w16max = $realtime - t_f; end
        else begin if ($realtime - t_f < 530) bad("8-bit strobe short"); if ($realtime - t_f < wmin8) wmin8 = $realtime - t_f; end end
    reg wc_d; always @(negedge cmd) if (live && wcy) begin : hold reg [15:0] s0; s0 = sd; #26 if (sd !== s0) bad("write data hold under 25 ns"); end
    always @(posedge clk) if (~dbo_n & dbd & ~(mr & ior)) bad("data bus fight");
    always @(posedge clk) if (zdir & drv) bad("Zorro bus fight");
    realtime t_as; always @(negedge as_n) t_as = $realtime;
    always @(posedge xlow) if (!as_n && $realtime - t_as > 60) bad("XRDY later than 60 ns");

    // ---- 68000 with wait states ----
    task chk(input [255:0] name, input [31:0] got, input [31:0] want); begin checks = checks + 1;
        if (got !== want) begin errs = errs + 1; $display("FAIL %0t %0s got %h want %h", $time, name, got, want); end end endtask
    reg [15:0] r; reg [31:0] seed = 7; realtime t0, dt;
    task rdc(input [23:0] ad_, input sz); begin #(($random(seed)&31)); a = ad_[23:1]; rd = 1; #(H); as_n = 0; t0 = $realtime;
        uds_n = sz & ad_[0]; lds_n = sz & ~ad_[0]; #(H) doe = 1; #(2*H); while (xlow) #(2*H); #(2*H) r = zd; #(H);
        as_n = 1; uds_n = 1; lds_n = 1; doe = 0; dt = $realtime - t0; #(3*H); end endtask
    task wrc(input [23:0] ad_, input [15:0] v, input sz); begin #(($random(seed)&31)); a = ad_[23:1]; #(H); as_n = 0; rd = 0; #(H);
        dw = v; drv = 1; doe = 1; #(H); uds_n = sz & ad_[0]; lds_n = sz & ~ad_[0]; #(H); while (xlow) #(2*H); #(3*H);
        as_n = 1; uds_n = 1; lds_n = 1; #(H/2) drv = 0; doe = 0; rd = 1; #(2.5*H); end endtask
    task rb(input [23:0] x, output [7:0] v); begin rdc(x, 1); v = x[0] ? r[7:0] : r[15:8]; end endtask
    task wb(input [23:0] x, input [7:0] v); wrc(x, x[0] ? {~v, v} : {v, ~v}, 1); endtask   // rubbish on the unused lane

    localparam [23:0] IO = 24'h200000, MEM = 24'h210000, REG = 24'h20FF00; reg [7:0] v; reg [15:0] w; integer k;
    initial begin
        if ($test$plusargs("vcd")) begin $dumpfile("tb_isa.vcd"); $dumpvars(0, tb); end
        for (i = 0; i < 32768; i = i + 1) m8[i] = i ^ (i >> 8); for (i = 0; i < 65536; i = i + 1) m16[i] = i * 3;
        for (i = 0; i < 8; i = i + 1) begin p8[i] = 8'h50 + i; p16[i] = 16'hA0B0 + i; end
        #2000 rst_n = 1; #400;
        // ---- two boards in one slot ----
        rdc(24'hE80004, 0); w[15:12] = ~r[15:12]; rdc(24'hE80006, 0); w[11:8] = ~r[15:12]; chk("first board is Janus", w[15:8], 8'h67);
        wb(24'hE8004A, 8'h00); wb(24'hE80048, 8'h30); #200 chk("chain still held", cfgout_n, 1);
        rdc(24'hE80000, 0); w[15:12] = r[15:12]; rdc(24'hE80002, 0); w[11:8] = r[15:12]; chk("second type 128K", w[15:8], 8'hC2);
        rdc(24'hE80006, 0); chk("second product", ~r[15:12] & 4'hF, 1);
        for (i = 0; i < 4; i = i + 1) begin rdc(24'hE80010 + 2*i, 0); w = {w[11:0], ~r[15:12]}; end chk("manufacturer 2011", w, 2011);
        wb(24'hE8004A, 8'h00); wb(24'hE80048, 8'h20); #200 chk("chain passed on", cfgout_n, 0);
        rdc(REG, 0); chk("id", r, 16'h4953); rdc(REG+2, 0); chk("page 0", r, 0);
        rb(24'h300000+24'h7FFF9, v); chk("Janus still answers", v, 8'hFF);
        chk("ISA in reset first", rdrv, 1); rdc(REG+6, 0); chk("status shows reset", r[2], 1);
        wait (!rdrv); #100 live = 1;
        // ---- 8-bit memory ----
        wb(REG+3, 8'h0D);
        for (k = 0; k < 24; k = k + 1) begin rb(MEM + 24'h0100 + k, v); w = (k + 256) ^ ((k + 256) >> 8); chk("m8 byte", v, w[7:0]); end
        rdc(MEM + 24'h0200, 0); chk("m8 word", r, {8'h02, 8'h03}); rdc(REG+6, 0); chk("answered 8-bit", r[1], 0);
        wrc(MEM + 24'h0300, 16'h1234, 0); chk("m8 even", m8[15'h300], 8'h12); chk("m8 odd", m8[15'h301], 8'h34);
        wb(MEM + 24'h0305, 8'h9A); chk("m8 odd byte", m8[15'h305], 8'h9A); chk("m8 neighbour", m8[15'h304], 8'h04 ^ 8'h03);
        wb(MEM + 24'h0306, 8'hBC); chk("m8 even byte", m8[15'h306], 8'hBC);
        // ---- 16-bit memory ----
        wb(REG+3, 8'hE0); rdc(MEM + 24'h0010, 0); chk("m16 word", r, {8'h18, 8'h00}); $display("16-bit memory word read: /AS low %0.0f ns", dt);
        rdc(REG+6, 0); chk("answered 16-bit", r[1], 1);
        wrc(MEM + 24'h0020, 16'hCAFE, 0); chk("m16 write", m16[16'h10], 16'hFECA);
        wb(MEM + 24'h0022, 8'h11); wb(MEM + 24'h0025, 8'h22); chk("m16 even byte", m16[16'h11], 16'h0011); chk("m16 odd byte", m16[16'h12], 16'h2236);
        rb(MEM + 24'h0025, v); chk("m16 odd read", v, 8'h22); rb(MEM + 24'h0020, v); chk("m16 even read", v, 8'hCA);
        wb(REG+3, 8'hE1); rdc(MEM + 24'h0010, 0); chk("page bit 16", r, {8'h18, 8'h80}); // word address 8008 * 3
        // ---- ports ----
        rb(IO + 24'h303, v); chk("p8 read", v, 8'h53); wb(IO + 24'h304, 8'hC4); chk("p8 write", p8[4], 8'hC4); chk("p8 others", p8[5], 8'h55);
        rdc(IO + 24'h300, 0); chk("p8 word", r, 16'h5051); $display("8-bit port, word read:   /AS low %0.0f ns", dt);
        rdc(IO + 24'h322, 0); chk("p16 word", r, 16'hB1A0); wrc(IO + 24'h324, 16'h3456, 0); chk("p16 write", p16[2], 16'h5634);
        wb(IO + 24'h327, 8'h5A); chk("p16 odd byte", p16[3], 16'h5AB3); rb(IO + 24'h327, v); chk("p16 odd read", v, 8'h5A);
        wb(REG+5, 8'h0A); rdc(IO + 24'h322, 0); chk("swapped word", r, 16'hA0B1); wrc(IO + 24'h328, 16'h1234, 0); chk("swapped write", p16[4], 16'h1234);
        rb(IO + 24'h322, v); chk("bytes never swap", v, 8'hB1); wb(REG+5, 8'h02);
        // ---- IOCHRDY ----
        rb(IO + 24'h340, v); chk("slow card", v, 8'h77); chk("waited", dt > 3000, 1);
        rb(IO + 24'h348, v); chk("dead card reads FF", v, 8'hFF); chk("gave up", dt < 25000, 1); rdc(REG+6, 0); chk("timeout flag", r[0], 1);
        wb(REG+7, 8'h01); rdc(REG+6, 0); chk("flag cleared", r[0], 0); rb(IO + 24'h303, v); chk("bus alive after", v, 8'h53);
        rb(IO + 24'h123, v); chk("empty port", v, 8'hFF);
        // ---- interrupts ----
        #5000; rdc(REG+10, 0); chk("nothing pending", r, 0); irqs[5] = 1; irqs[15] = 1; #5000; rdc(REG+8, 0); chk("live", r, 16'h8020);
        rdc(REG+10, 0); chk("pending", r, 16'h8020); chk("masked", int2, 0); wrc(REG+12, 16'h0020, 0); chk("enable needed", int2, 0); wb(REG+5, 8'h06); #100 chk("INT2", int2, 1);
        irqs[5] = 0; #5000; chk("latched", int2, 1); wrc(REG+10, 16'h0020, 0); #100 chk("cleared", int2, 0); rdc(REG+10, 0); chk("other kept", r, 16'h8000);
        irqs[0] = 0; #5000; rdc(REG+10, 0); chk("IOCHCK", r[0], 1); irqs[0] = 1;
        // ---- random mix ----
        wb(REG+3, 8'h0D);
        for (k = 0; k < 500; k = k + 1) begin i = $random(seed) & 32'h7FFE; w = $random(seed);
            case (k % 4) 0: begin wrc(MEM + i, w, 0); chk("rnd m8 w", {m8[i], m8[i+1]}, w); end
                1: begin m8[i] = w[15:8]; m8[i+1] = w[7:0]; rdc(MEM + i, 0); chk("rnd m8 r", r, w); end
                2: begin wrc(IO + 24'h320 + (i & 14), w, 0); chk("rnd p16 w", p16[(i>>1)&7], {w[7:0], w[15:8]}); end
                3: begin p16[(i>>1)&7] = w; rdc(IO + 24'h320 + (i & 14), 0); chk("rnd p16 r", r, {w[7:0], w[15:8]}); end endcase end
        // ---- refresh keeps going, and ISA reset works ----
        k = n_rf; #150000; chk("ten refreshes in 150 us", n_rf - k >= 9 && n_rf - k <= 11, 1);
        live = 0; wb(REG+5, 8'h03); #100 chk("software reset", rdrv, 1); wb(REG+5, 8'h02); wait (!rdrv); live = 1; #2000 rb(IO + 24'h303, v); chk("after reset", v, 8'h53);
        $display("strobes: 8-bit at least %0.0f ns, 16-bit at most %0.0f ns, %0d ISA cycles, %0d refreshes", wmin8, w16max, n_cyc, n_rf);
        if (errs == 0) $display("PASS: %0d checks", checks); else $display("FAILED: %0d problems, %0d checks", errs, checks); $finish;
    end
    initial begin #30_000_000 $display("FAILED: hung after %0d checks, a=%h st=%0d req=%b xlow=%b chrdy=%b rdrv=%b", checks, {a,1'b0}, dut.u_i.u_m.st, dut.u_i.req, xlow, chrdy, rdrv); $finish; end
endmodule
