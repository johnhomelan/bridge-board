// Self-checking testbench. Bus cycles follow 7.09 MHz 68000 timing.
`timescale 1ns/1ps
module tb;
    localparam H = 70.5;                 // half a 68000 clock
    reg clk = 0; always #10 clk = ~clk;  // 50 MHz
    reg rst_n = 0, as_n = 1, uds_n = 1, lds_n = 1, rd = 1, doe = 0, cfgin_n = 0;
    reg [23:1] a = 23'h7FFFFF; reg [15:0] dw = 0; reg drv = 0;
    wire [15:0] dout; wire oe, slave_n, cfgout_n, int2;
    wire [15:0] bus = oe ? dout : drv ? dw : 16'hzzzz;
    reg [1:0] pc_we = 0; reg [16:1] pc_addr = 0; reg [15:0] pc_d = 0; wire [15:0] pc_q;
    reg [7:0] evt = 0;
    wire pc_ready, pc_reset, i3, i7, ks, bufa, mda, spk, dr; wire [7:0] kd, mode; wire [1:0] fl;
    integer errs = 0, checks = 0, n3 = 0, n7 = 0, nk = 0, i;
    reg [15:0] r; reg [31:0] seed = 1;

    z2_janus dut (.io_space(1'b0), .clk(clk), .z_rst_n(rst_n), .z_as_n(as_n), .z_uds_n(uds_n), .z_lds_n(lds_n),
        .z_read(rd), .z_doe(doe), .z_cfgin_n(cfgin_n), .z_a(a), .z_d_in(bus), .z_d_out(dout),
        .z_d_oe(oe), .z_slave_n(slave_n), .z_cfgout_n(cfgout_n), .z_int2(int2),
        .pc_we(pc_we), .pc_addr(pc_addr), .pc_d(pc_d), .pc_q(pc_q), .pc_evt(evt),
        .pc_ready(pc_ready), .pc_reset(pc_reset), .irq3_req(i3), .irq7_req(i7), .kbd_stb(ks),
        .kbd_data(kd), .mode(mode), .buf_at_a0000(bufa), .default_mda(mda), .speaker_on(spk),
        .drive_to_pc(dr), .flipper(fl));
    always @(posedge clk) begin n3 = n3 + i3; n7 = n7 + i7; nk = nk + ks; end
    always @(posedge clk) if (oe && drv) begin errs = errs + 1; $display("FAIL bus fight"); end

    task chk(input [255:0] name, input [31:0] got, input [31:0] want); begin
        checks = checks + 1;
        if (got !== want) begin errs = errs + 1; $display("FAIL %0s got %h want %h", name, got, want); end
    end endtask

    // sz: 0 word, 1 byte
    task rdcyc(input [23:0] ad, input sz); begin
        #(($random(seed) & 15)); a = ad[23:1]; rd = 1; #(H);
        as_n = 0; uds_n = sz & ad[0]; lds_n = sz & ~ad[0]; #(H) doe = 1;
        #(4*H); r = bus; #(H);
        as_n = 1; uds_n = 1; lds_n = 1; doe = 0; #(H);
    end endtask
    task wrcyc(input [23:0] ad, input [15:0] v, input sz); begin
        #(($random(seed) & 15)); a = ad[23:1]; #(H); as_n = 0; rd = 0; #(H);
        dw = v; drv = 1; doe = 1; #(H); uds_n = sz & ad[0]; lds_n = sz & ~ad[0];
        #(4*H); as_n = 1; uds_n = 1; lds_n = 1; #(H/2) drv = 0; doe = 0; rd = 1; #(H/2);
    end endtask
    function [7:0] by(input odd); by = odd ? r[7:0] : r[15:8]; endfunction
    task rb(input [23:0] ad, output [7:0] v); begin rdcyc(ad, 1); v = by(ad[0]); end endtask
    task wb(input [23:0] ad, input [7:0] v); wrcyc(ad, {v, v}, 1); endtask
    task pcw(input [16:0] ad, input [15:0] v); begin
        @(negedge clk) pc_addr = ad[16:1]; pc_d = v; pc_we = 3; @(negedge clk) pc_we = 0; end endtask
    task pcr(input [16:0] ad); begin @(negedge clk) pc_addr = ad[16:1]; @(negedge clk) r = pc_q; end endtask
    task event_(input [7:0] e); begin @(negedge clk) evt = e; @(negedge clk) evt = 0; end endtask
    task cfgbyte(input [7:0] ad, input inv, output [7:0] v); reg [7:0] h, l; begin
        rb(24'hE80000 + ad, h); rb(24'hE80000 + ad + 2, l);
        v = {h[7:4], l[7:4]} ^ {8{inv}}; end endtask

    localparam [23:0] B = 24'h280000, IO = B + 24'h7E000;   // I/O view, offset 1E000
    reg [7:0] v; reg [15:0] w0;
    initial begin
        if ($test$plusargs("vcd")) begin $dumpfile("tb.vcd"); $dumpvars(0, tb); end
        #2000 rst_n = 1; #400;
        // ---- autoconfig ----
        cfgin_n = 1; rdcyc(24'hE80000, 0); chk("not our turn", slave_n & (r === 16'hzzzz), 1); cfgin_n = 0;
        cfgbyte(8'h00, 0, v); chk("er_Type", v, 8'hC4);
        cfgbyte(8'h04, 1, v); chk("product", v, 8'h67);
        cfgbyte(8'h08, 1, v); chk("flags", v, 8'h80);
        cfgbyte(8'h10, 1, v); chk("mfr hi", v, 8'h02);
        cfgbyte(8'h14, 1, v); chk("mfr lo", v, 8'h01);
        for (i = 8'h18; i < 8'h40; i = i + 4) begin cfgbyte(i, 1, v); chk("reserved", v, 0); end
        cfgbyte(8'h40, 0, v); chk("int reg", v, 0);
        chk("cfgout idle", cfgout_n, 1);
        wb(24'hE8004A, 8'h80); chk("half configured", cfgout_n, 1);
        wb(24'hE80048, 8'h28); #100 chk("cfgout", cfgout_n, 0);
        rdcyc(24'hE80000, 0); chk("left E80000", r === 16'hzzzz, 1);
        rdcyc(24'h300000, 0); chk("above window", r === 16'hzzzz, 1);
        rdcyc(24'h27FFFE, 0); chk("below window", r === 16'hzzzz, 1);
        wait (pc_ready);
        // ---- register reset values ----
        rb(IO+16'h1FF7, v); chk("mode rst", v, 8'h00);
        rb(IO+16'h1FF9, v); chk("mask rst", v, 8'hFF);
        rb(IO+16'h1FFB, v); chk("pcint rst", v, 8'hFF);
        rb(IO+16'h1FFD, v); chk("ctrl rst", v, 8'hFE);
        rb(IO+16'h1FF3, v); chk("pcstat", v, 8'hFE);
        // ---- PC reset ----
        chk("pc held", pc_reset, 1);
        rb(IO+16'h1FF5, v); chk("pc released", pc_reset, 0);
        wb(IO+16'h1FFD, 8'hFA); chk("pc reset again", pc_reset, 1);
        wb(IO+16'h1FFD, 8'hFE); chk("still held", pc_reset, 1);
        rb(IO+16'h1FF5, v); chk("released again", pc_reset, 0);
        // ---- mode register and views ----
        wb(IO+16'h1FF7, 8'hB8); rb(IO+16'h1FF7, v); chk("mode bit7", v, 8'h38); chk("buf A0000", bufa, 1);
        wrcyc(B+24'h00100, 16'h1234, 0); pcr(17'h00100); chk("byte view to PC", r, 16'h3412);
        wrcyc(B+24'h20102, 16'h1234, 0); pcr(17'h00102); chk("word view to PC", r, 16'h1234);
        rdcyc(B+24'h20102, 0); chk("word view back", r, 16'h1234);
        rdcyc(B+24'h00102, 0); chk("byte view of it", r, 16'h3412);
        wb(B+24'h00105, 8'hA5); pcr(17'h00104); chk("odd byte", r, 16'hA500);
        wb(B+24'h00104, 8'h5A); pcr(17'h00104); chk("even byte", r, 16'hA55A);
        pcw(17'h10000, 16'hC0E4); rdcyc(B+24'h50000, 0); w0 = r;   // PC bytes E4 C0
        chk("gfx planes", w0, {8'b11001000, 8'b10101000});
        rb(B+24'h50000, v); chk("gfx plane 0", v, 8'b11001000);
        rb(B+24'h50001, v); chk("gfx plane 1", v, 8'b10101000);
        wrcyc(B+24'h50000, 16'hFFFF, 0); pcr(17'h10000); chk("gfx read-only", r, 16'hC0E4);
        wrcyc(B+24'h1C010, 16'hBEEF, 0); pcr(17'h1C010); chk("mono RAM", r, 16'hEFBE);
        // ---- parameter RAM aliasing ----
        wrcyc(B+24'h18000, 16'hCAFE, 0); pcr(17'h18000); chk("param separate", r, 16'hFECA);
        wb(IO+16'h1FF7, 8'h40); chk("buf D0000", bufa, 0);
        wrcyc(B+24'h18010, 16'hF00D, 0); pcr(17'h00010); chk("param aliases buffer", r, 16'h0DF0);
        // ---- windows that must not decode ----
        rdcyc(B+24'h1FFFE, 0); chk("I/O in byte view", r, 0);
        rdcyc(B+24'h60100, 0); chk("RAM in I/O view", r, 0);
        wb(B+24'h1FFF9, 8'h00); rb(IO+16'h1FF9, v); chk("mask safe", v, 8'hFF);
        // ---- I/O backing RAM ----
        wb(IO+16'h01FF, 8'h0E); rb(IO+16'h01FF, v); chk("CRTC index", v, 8'h0E);
        pcw(17'h1E13E, 16'h8000); rb(IO+16'h013F, v); chk("PC wrote COM2 LCR", v, 8'h80);
        // ---- interrupts ----
        event_(8'h10); chk("masked", int2, 0);
        wb(IO+16'h1FF9, 8'h00); chk("INT2", int2, 1);
        event_(8'h80);
        rb(IO+16'h1FF1, v); chk("status", v, 8'h90); chk("INT2 off", int2, 0);
        rb(IO+16'h1FF1, v); chk("status cleared", v, 0);
        event_(8'h02); wb(IO+16'h1FFD, 8'hFF); chk("global off", int2, 0);
        wb(IO+16'h1FFD, 8'hFC); rb(IO+16'h1FFD, v); chk("ctrl bit1 forced", v, 8'hFE); chk("global on", int2, 1);
        rb(IO+16'h1FF1, v); chk("status 2", v, 8'h02);
        // No event may be lost, whenever it lands against a clearing read.
        for (i = 0; i < 40; i = i + 1) begin
            fork rb(IO+16'h1FF1, v); begin #(i*13) event_(8'h20); end join
            if (!v[5]) begin rb(IO+16'h1FF1, v); end
            chk("event kept", v, 8'h20);
        end
        // ---- PC interrupts, keyboard, config ----
        n3 = 0; n7 = 0; nk = 0;
        wb(IO+16'h1FFB, 8'hFD); wb(IO+16'h1FFB, 8'hFD); wb(IO+16'h1FFB, 8'hF7); wb(IO+16'h1FFB, 8'hFF);
        #100 chk("IRQ3 count", n3, 2); chk("IRQ7 count", n7, 1);
        wb(IO+16'h1FFF, 8'h1C); #100 chk("kbd once", nk, 1); chk("kbd data", kd, 8'h1C);
        wb(IO+16'h1F9F, 8'd9); chk("default MDA", mda, 1);
        wb(IO+16'h1F9F, 8'd6); chk("speaker off", spk, 0);
        wb(IO+16'h1F9F, 8'd11); chk("drive to PC", dr, 1);
        // ---- TAS: read then write inside one /AS ----
        wb(B+24'h00200, 8'h01);
        a = (B+24'h200)>>1; rd = 1; #(H) as_n = 0; uds_n = 0; doe = 1; #(5*H) v = bus[15:8]; uds_n = 1; #(2*H);
        rd = 0; #(H) dw = 16'h8181; drv = 1; #(H) uds_n = 0; #(4*H) uds_n = 1; as_n = 1; #(H/2) drv = 0; rd = 1; doe = 0; #(H);
        chk("TAS read", v, 8'h01); rb(B+24'h00200, v); chk("TAS write", v, 8'h81);
        // ---- random traffic, both directions ----
        for (i = 0; i < 400; i = i + 1) begin
            w0 = $random(seed); a = 0;
            if (i & 1) begin wrcyc(B+24'h20000+{i[8:0],1'b0}, w0, 0); pcr({7'd0,i[8:0],1'b0}); end
            else begin pcw({7'd0,i[8:0],1'b0}, w0); rdcyc(B+24'h20000+{i[8:0],1'b0}, 0); end
            chk("random", r, w0);
        end
        // ---- short reset, as from the 68000 RESET instruction ----
        rst_n = 0; #17000 rst_n = 1; #200;
        chk("unconfigured", cfgout_n, 1); chk("pc held", pc_reset, 1);
        wait (pc_ready); pcr(17'h00102); chk("RAM cleared", r, 0);
        wb(24'hE8004C, 8'h00); #100 chk("shut up passes chain", cfgout_n, 0);
        rdcyc(24'hE80000, 0); chk("shut up silent", r === 16'hzzzz, 1);
        if (errs == 0) $display("PASS: %0d checks", checks); else $display("FAILED: %0d of %0d", errs, checks);
        $finish;
    end
    initial begin #20_000_000 $display("FAILED: timeout"); $finish; end
endmodule
