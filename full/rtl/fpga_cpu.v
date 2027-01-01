// CPU FPGA: 486 bus controller, SRAM, PC chipset, BIOS loader. All of it but the link and the time
// base runs on clk, the 486's bus clock, whose speed the jumpers set (clocks.v).
//
// Timing. The PLL sends the 486 its clock early enough that it sees each edge about 2.5 ns before
// this FPGA does (see TIMING in full/README.md). The same clocks serve every speed, but for 40 MHz, and 33 with both jumpers fitted (at40):
//
//   T1  | address, ADS#                  | latched at the end
//   T2  | decoded; SRAM already reading  |
//   T2  | BRDY#; WE# in the first half   | a burst goes on with two clocks for each further word, three at 40 MHz
//
// At 40 MHz there is one more T2 after T1, in which the address settles.
//
// The 486's cache holds SRAM below A0000 and above 1 MB only: KEN# is low at rest and goes high for
// everything else. The cache is write-through, so SRAM is always up to date; when DMA writes to it,
// EADS# makes the 486 drop its copy, with the address sent back through the turned-round buffers.
//
// Anything not in SRAM is split into byte or word steps for the chipset or, over the link, for the
// shared RAM and the ISA bus, while the 486 waits.
//
// The VGA is a chip of its own on the same bus (fpga_video.v): v_sel tells it that a cycle is its own, v_ok that it can take one or has the answer.
//
// Whenever this FPGA needs the SRAM for itself (DMA) it takes the bus with BOFF#: the 486 lets
// go within a clock, even in the middle of a cycle, and starts that cycle again afterwards.
`default_nettype none
module fpga_cpu #(parameter FLASH_BASE = 24'h200000,
    parameter ROM_BYTES = 262144, parameter CACHE = 1) (
    input  wire        clk50,
    // 486
    output wire        cpu_clk,
    output reg         cpu_reset, cpu_boff_n, cpu_brdy_n, cpu_ken_n, cpu_eads_n, cpu_a20m_n, output wire cpu_intr, cpu_nmi,
    input  wire        cpu_ads_n, cpu_wr, cpu_dc, cpu_mio, cpu_a31, cpu_blast_n, cpu_lock_n,
    // local 3.3 V bus, shared by the 486 buffers, the SRAM and this FPGA
    inout  wire [24:2] la, inout wire [3:0] lbe_n, inout wire [31:0] ld,
    output reg         abuf_to_cpu, output wire dbuf_oe_n, output reg dbuf_to_cpu,  // the address buffers are off while cpu_reset is high
    output reg         sr_oe_n, output wire sr_we_n,         // the chips are selected by A24-A23 through a 74LVC139
    // BIOS flash
    output reg         fl_cs_n, output reg fl_si, input wire fl_so,
`ifndef SYNTHESIS
    output wire        fl_sck,
`endif
    // link to the bridge FPGA
    output wire [5:0]  lk_out, input wire [5:0] lk_in,
    output reg         v_sel, input wire v_ok               // the video chip
);
    wire clk;
    // safe levels from the moment the chip is configured, before the first clock
    reg db_off, db_on;
    initial begin cpu_reset = 1; cpu_boff_n = 1; cpu_brdy_n = 1; cpu_ken_n = 0; cpu_eads_n = 1; cpu_a20m_n = 1; abuf_to_cpu = 0; db_off = 1; dbuf_to_cpu = 0; sr_oe_n = 1; fl_cs_n = 1; fl_si = 0; v_sel = 0;
        own = 0; od_oe = 0; we_p = 0; we_n = 0; end
    reg [2:0] banks = 1;                                    // 8 MB banks fitted, counted at power-up
    // The jumper setting comes over the link. Until it does, clk idles at the lowest speed in reset.
    reg [7:0] por50 = 0; always @(posedge clk50) if (~&por50) por50 <= por50 + 1'b1;
    wire rst50 = ~&por50;
    reg [1:0] speed = 0; reg spd_ok = 0; reg [6:0] settle = 0;
    clocks u_clk (.clk50(clk50), .speed(speed), .cclk(clk), .cpu(cpu_clk));
    reg [1:0] go = 0; reg [7:0] por = 0;
    always @(posedge clk) begin go <= {go[0], &settle}; if (~go[1]) por <= 0; else if (~&por) por <= por + 1'b1; end
    wire rst = ~&por;
    wire tick_pit, tick_32k; timebase u_tb (.clk50(clk50), .cclk(clk), .tick_pit(tick_pit), .tick_32k(tick_32k));

    // ---- link ----
    reg lk_v; reg [52:0] lk_d; wire lk_rdy, rx_v; wire [22:0] rx;
    wire tf, te, tr, re, rv50; wire [52:0] td; wire [22:0] rx50; assign lk_rdy = ~tf, rx_v = ~re;
    link_tx #(9) u_tx (.clk(clk50), .rst(rst50), .valid(~te), .data(td), .ready(tr), .pin(lk_out));
    link_rx #(4) u_rx (.clk(clk50), .rst(rst50), .pin(lk_in), .valid(rv50), .data(rx50));
    afifo #(53) u_ft (.wclk(clk), .wrst(1'b0), .we(lk_v), .wd(lk_d), .full(tf), .rclk(clk50), .rrst(1'b0), .re(tr), .rd(td), .empty(te));
    afifo #(23) u_fr (.wclk(clk50), .wrst(1'b0), .we(rv50), .wd(rx50), .full(), .rclk(clk), .rrst(1'b0), .re(1'b1), .rd(rx), .empty(re));
    always @(posedge clk50) begin
        if (rv50 && rx50[22:16] == {3'd5, 4'hA} && ~spd_ok) begin spd_ok <= 1; speed <= rx50[11:10]; end
        if (spd_ok & ~&settle) settle <= settle + 1'b1;
    end
    reg [15:0] isa_irq; reg [7:0] drq; reg [7:0] jstat; reg jr_ready, jr_reset; reg irq3_stb, irq7_stb, key_stb; reg [7:0] key; reg resp; reg [15:0] resp_d; reg alive, v_on;
    always @(posedge clk) begin
        irq3_stb <= 0; irq7_stb <= 0; key_stb <= 0; resp <= 0;
        if (rst) begin isa_irq <= 0; drq <= 0; jstat <= 0; jr_ready <= 0; jr_reset <= 1; alive <= 0; v_on <= 0; key <= 0; resp_d <= 0; end
        else if (rx_v) case (rx[22:20])
            1: begin resp <= 1; resp_d <= rx[15:0]; end
            2: isa_irq <= rx[15:0];
            3: drq <= rx[7:0];
            4: begin key_stb <= 1; key <= rx[7:0]; end
            5: begin jstat <= rx[7:0]; jr_reset <= rx[8]; jr_ready <= rx[9]; alive <= (rx[19:16] == 4'hA); v_on <= rx[12]; end
            6: begin irq3_stb <= rx[0]; irq7_stb <= rx[1]; end
            default: ;
        endcase
    end

    // ---- a copy of the Janus shared memory ----
    // The real one is in the bridge FPGA, which says every write there, whoever makes it, in the order in which it happens. So the 486 can read here in a few clocks
    // instead of asking across the link. Its own writes go over there and come back like the Amiga's; until all of them have, it does not read here (owr). Interrupts and
    // answers never overtake a write. The first 16 KB, with the locks, and the I/O page are not here. cp_ok: everything has been said since the last reset.
    reg cp_ok, cw_we, cw_pc; reg [1:0] cw_be; reg [15:0] cw_d; reg [16:1] cw_a, ea; reg [1:0] ebe; reg pinc; reg [3:0] owr; reg [1:0] oz; reg [16:2] cr_a; wire [31:0] cq;
    always @(posedge clk) begin
        cw_we <= 0; cw_pc <= 0; oz <= {oz[0], (owr == 0) & ~cw_pc & ~pinc};
        if (rst) begin cp_ok <= 0; ea <= 0; ebe <= 3; owr <= 0; cw_be <= 0; cw_d <= 0; cw_a <= 0; end
        else begin
            owr <= owr + pinc - cw_pc;
            if (rx_v & (rx[22:20] == 7)) begin if (rx[16]) cp_ok <= 1; else begin ea <= rx[15:0]; ebe <= rx[19:18]; end end
            if (rx_v & (rx[22:20] == 0)) begin cw_we <= 1; cw_pc <= rx[16]; cw_a <= ea; cw_be <= ebe; cw_d <= rx[15:0]; ea <= ea + 1'b1; ebe <= 3; end
            if (rx_v & (rx[22:20] == 5) & ~rx[9]) cp_ok <= 0;
        end
    end
    janus_copy u_cp (.clk(clk), .we(cw_we), .be(cw_be), .wa(cw_a), .wd(cw_d), .ra(cr_a), .q(cq));
    wire m_mda = jstat[3], m_cga = jstat[4], buf_a0 = jstat[7];

    // ---- chipset ----
    reg [15:0] io_a; reg io_rd, io_wr; reg [7:0] io_d; wire [7:0] io_q; wire a20, sw_reset, key_ack; reg inta; wire [7:0] vec, post;
    wire m_req, m_we; wire [23:0] m_addr; wire [1:0] m_be; wire [15:0] m_wd; reg m_ack; reg [15:0] m_rd;
    wire i_req, i_we, i_tc; wire [2:0] i_ch; wire [15:0] i_wd; reg i_ack; wire intr_i, nmi_i, cs_hit;
    wire crst = rst | cold; wire spk; reg spk_s;
    reg cold;                                               // resets the chipset with the 486 on a Janus reset
    chipset u_c (.banks(banks), .clk(clk), .rst(crst), .tick_pit(tick_pit), .tick_32k(tick_32k), .a(io_a), .rd(io_rd), .wr(io_wr), .d(io_d), .q(io_q), .hit(cs_hit), .isa_irq(isa_irq),
        .irq3_stb(irq3_stb), .irq7_stb(irq7_stb), .key_stb(key_stb), .key(key), .key_ack(key_ack), .intr(intr_i), .nmi(nmi_i),
        .inta(inta), .vec(vec), .a20(a20), .cpu_reset(sw_reset), .speaker(spk), .post(post), .drq(drq),
        .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_be(m_be), .m_wd(m_wd), .m_ack(m_ack), .m_rd(m_rd),
        .i_req(i_req), .i_we(i_we), .i_ch(i_ch), .i_tc(i_tc), .i_wd(i_wd), .i_ack(i_ack), .i_rd(resp_d));
    wire [31:0] li;                                         // the data lines, coming in
    // ---- VGA ----
    wire v_hit, v_cand, v_same; wire [31:0] v_cq; reg vok_r, v_take, vp; reg [2:0] vfw;
    always @(posedge clk) vok_r <= v_ok;
    vga_host u_v (.clk(clk), .rst(crst), .on(v_on), .a(qa), .q31(q31), .mio(qmio), .dc(qdc), .wr(qwr), .m_mda(m_mda), .m_cga(m_cga), .buf_a0(buf_a0),
        .hit(v_hit), .cand(v_cand), .ok(v_same), .q(v_cq), .take(v_take), .be(pend), .d(li));
    reg intr_r, nmi_r; always @(posedge clk) begin intr_r <= intr_i; nmi_r <= nmi_i; end
    assign cpu_intr = intr_r; assign cpu_nmi = nmi_r;

    // ---- local bus pins ----
    reg own; reg [24:0] oa; reg [3:0] obe; reg [31:0] od, od_n; reg od_oe, oe_n;
    assign la = own ? oa[24:2] : 23'bz;
    assign lbe_n = own ? ~obe : 4'bz;
    // Data out. These registers are doubled in the pads, switch and all, so that a word is at the pins within one clock of 33 MHz; od and od_oe are what the logic sees of them.
    always @(posedge clk) begin od <= od_n; od_oe <= oe_n; end
`ifdef SYNTHESIS
    genvar pg; generate for (pg = 0; pg < 32; pg = pg + 1) begin : pad
        wire o, t;
        (* syn_useioff = "1", ioff_dir = "output" *) TRELLIS_FF #(.GSR("DISABLED"), .CEMUX("1"), .CLKMUX("CLK"), .LSRMUX("LSR"), .SRMODE("LSR_OVER_CE"), .REGSET("RESET")) q (.CLK(clk), .DI(od_n[pg]), .Q(o));
        (* syn_useioff = "1", ioff_dir = "output" *) TRELLIS_FF #(.GSR("DISABLED"), .CEMUX("1"), .CLKMUX("CLK"), .LSRMUX("LSR"), .SRMODE("LSR_OVER_CE"), .REGSET("SET"))   e (.CLK(clk), .DI(~oe_n), .Q(t));
        TRELLIS_IO #(.DIR("BIDIR")) p (.B(ld[pg]), .I(o), .T(t), .O(li[pg]));
    end endgenerate
`else
    assign ld = od_oe ? od : 32'bz; assign li = ld;
`endif
    // WE# is low for the first half of the clock after we_p changes. One input of the XOR moves at a time.
    reg we_p, we_n; always @(negedge clk) we_n <= we_p;
    assign sr_we_n = ~(we_p ^ we_n);

    // ---- BIOS loader: 4-byte header (42 42 and a 16-bit shadow map), then 256 KB for C0000-FFFFF ----
    reg [15:0] shadow; reg [31:0] rv [0:3];                 // rv: the last 16 bytes, for the reset vector
    reg loaded, bad; reg [18:0] bcnt; reg [7:0] bsh; reg [2:0] bbit; reg fphase, fgo, fen; reg [5:0] ccnt; reg byte_v; reg [15:0] bw;
`ifdef SYNTHESIS
    wire tsall = 1'b0; USRMCLK u_mclk (.USRMCLKI(fphase), .USRMCLKTS(tsall));        // the pin belongs to the configuration logic
`else
    assign fl_sck = fphase;
`endif
    wire [31:0] cmd = {8'h03, FLASH_BASE};
    reg ld_req, ld_we; reg [24:0] ld_a; reg [15:0] ld_w; wire ld_ack;
    reg copied; reg [5:0] ps; reg [3:0] pok; wire [5:0] pr = ps - 6'd8;           // memory probe
    always @(posedge clk)
        if (rst) begin fl_cs_n <= 1; fl_si <= 0; fphase <= 0; ccnt <= 0; fen <= 0; bcnt <= 0; bbit <= 0; bsh <= 0; loaded <= 0; bad <= 0; shadow <= 0; ld_req <= 0; byte_v <= 0; bw <= 0; ld_a <= 0; ld_w <= 0; ld_we <= 1; copied <= 0; ps <= 0; pok <= 0; banks <= 1; end
        else if (copied & ~loaded) begin
            // Which banks are fitted? Write a different pattern to both chips of each bank, then read them
            // back, each time after a write of zeros elsewhere so that an empty bus cannot answer right.
            if (ld_ack) begin
                ld_req <= 0; ps <= ps + 1'b1;
                if (ps >= 8 && ps[0] && m_rd != pat(pr[3:2], pr[1])) pok[pr[3:2]] <= 0;
                if (ps == 8) pok <= 4'b1111;
            end else if (~ld_req & ~m_done) begin
                if (ps == 24) begin
                    loaded <= 1; banks <= (pok[1:0] == 2'b11) ? (pok[3:2] == 2'b11) ? 3'd4 : pok[2] ? 3'd3 : 3'd2 : 3'd1;
                end else begin
                    ld_req <= 1; ld_we <= (ps < 8) | ~ps[0];
                    if (ps < 8)       begin ld_a <= {ps[2:1], 21'h080000, ps[0], 1'b0}; ld_w <= pat(ps[2:1], ps[0]); end
                    else if (~ps[0])  begin ld_a <= 25'h0100010; ld_w <= 0; end
                    else              ld_a <= {pr[3:2], 21'h080000, pr[1], 1'b0};
                end
            end
        end else if (~loaded) begin
            fen <= ~fen; if (fen) fl_cs_n <= 0; byte_v <= 0; if (ld_ack) ld_req <= 0;   // SCK is a quarter of clk
            if (fl_cs_n) begin fphase <= 0; fl_si <= cmd[31]; end
            else if (fen) begin
                fphase <= ~fphase;
                if (fphase) begin                            // falling edge: next command bit
                    if (ccnt != 32) begin ccnt <= ccnt + 1'b1; fl_si <= cmd[30 - ccnt[4:0]]; end
                end else if (ccnt == 32) begin               // rising edge: take a bit
                    bsh <= {bsh[6:0], fl_so}; bbit <= bbit + 1'b1; byte_v <= &bbit;
                end
            end
            if (byte_v) begin
                bcnt <= bcnt + 1'b1; bw <= {bsh, bw[15:8]};
                if (bcnt < 2 && bsh != 8'h42) bad <= 1;
                if (bcnt[0] && bcnt == 3) shadow <= bad ? 16'h0000 : {bsh, bw[15:8]};
                if (bcnt[0] && bcnt > 3) begin
                    ld_req <= 1; ld_w <= {bsh, bw[15:8]}; ld_a <= 25'h100000 - ROM_BYTES + bcnt - 24'd5;
                    if (~bcnt[1]) rv[bcnt[3:2] - 2'd1][15:0] <= {bsh, bw[15:8]}; else rv[bcnt[3:2] - 2'd1][31:16] <= {bsh, bw[15:8]};
                end
                if (bcnt == ROM_BYTES + 3) begin fl_cs_n <= 1; end
            end
            if (bcnt == ROM_BYTES + 4 && ~ld_req) begin copied <= 1; fl_cs_n <= 1; end
        end

    function [15:0] pat(input [1:0] b, input hi); pat = 16'h5AC3 ^ {4{1'b0, b, hi}} ^ {16{hi}}; endfunction

    // ---- 486 cycles ----
    reg [31:0] rvq; always @(posedge clk) rvq <= rv[qa[3:2]];
    localparam IDLE = 0, RDY = 1, NEXT = 2, STEP = 3, CHIP = 4, LINK = 5, BURST = 6, DONE = 7, CAPT = 8, INTA = 9, CHK = 10, ROM = 11, PRE = 12, VW = 13, VC = 14, VWAIT = 15, LC = 16, LC2 = 17;
    reg [4:0] st; reg [24:2] qa; reg q31, qwr, qdc, qmio, qlk, fast; reg [3:0] pend; reg [31:0] qd; reg [1:0] n; reg step16, stepodd; reg [15:0] idx3b, idx3d; reg fcr80;
    reg lk_cpu; reg lk_busy; reg ka; reg bwait; wire at40 = speed[1];      // one clock more for each word: 40 MHz, and 33 with both jumpers. speed never changes while the 486 runs
    // At 40 MHz the address comes too late to be used at the end of T1: only ADS# is taken there, the rest a clock later. Every cycle is one clock longer.
    reg ads_q, room_q; wire late = at40 & ~ads_q & room_q;   // a cycle has begun and its address is taken at the end of this clock
    // Writes to SRAM at 40 MHz take three clocks all the same: in the clock in which the address is waited for it is also looked at, and the next one is the last. The data
    // must be through the buffers by then, so those are switched on half a clock early (db_on); they point that way whenever nothing is read.
    reg [24:16] lh = 0; always @(negedge clk) lh <= la[24:16];      // registers of its own, in the middle of that clock: the pins must not be loaded with more, 33 MHz is tight
    wire quick = (speed == 2'b10) & late & cpu_wr & cpu_mio & ~cpu_a31 & ((lh[24:16] < 9'h00A) | ((lh[24:20] != 0) & ({1'b0, lh[24:23]} < banks)));
    assign dbuf_oe_n = db_off & ~db_on; always @(negedge clk) db_on <= (speed == 2'b10) & late & cpu_wr; initial db_on = 0;      // db_off is low before db_on ends
    wire [24:14] pm = qa[24:14];
    wire low_ram  = (pm[24:16] < 9'h00A);
    wire ext_ram  = (pm[24:20] != 0) & ({1'b0, pm[24:23]} < banks);
    wire rom_area = (pm[24:18] == 7'b0000011);
    wire rom_hit  = rom_area & shadow[pm[17:14]] & (v_on | m_cga | m_mda | (pm[17:15] != 0));   // C0000-C7FFF is a video BIOS: hidden when an ISA card brings its own
    wire hit      = qmio & (qdc | ~qwr) & ~q31 & (low_ram | ext_ram | rom_hit);
    // the copy of the Janus memory: is this cycle for it, and where
    wire c_buf = (qa[23:16] == (buf_a0 ? 8'h0A : 8'h0D)), c_mono = m_mda & (qa[23:13] == 11'b00001011000), c_col = m_cga & (qa[23:15] == 9'b000010111);
    always @* cr_a = c_buf ? {1'b0, qa[15:2]} : c_mono ? {4'b1110, qa[12:2]} : {2'b10, qa[14:2]};
    reg cp_hit, cp_nx; always @(posedge clk) cp_hit <= qmio & ~q31 & ~qa[24] & (c_buf | c_mono | c_col) & (cr_a[16:14] != 0) & ~(&cr_a[16:13]) & ~qwr & ~qlk & cp_ok;
    // the 24-bit address of the current step
    // It is worked out over two clocks (state PRE) and then stands still while the step runs.
    wire        h_c  = (pend[1:0] == 0);
    wire [1:0]  hb_c = h_c ? pend[3:2] : pend[1:0];
    reg         h; reg [1:0] hb; reg [15:0] hd; reg [23:0] sa;
    always @(posedge clk) begin
        h <= h_c; hb <= hb_c; hd <= h_c ? qd[31:16] : qd[15:0];
        sa <= {qa[23:2], h_c, ~hb_c[0]};
    end
    wire is_io = ~qmio & qdc;
    // shared memory
    wire s_buf = (sa[23:16] == (buf_a0 ? 8'h0A : 8'h0D)), s_mono = m_mda & (sa[23:13] == 11'b00001011000), s_col = m_cga & (sa[23:15] == 9'b000010111);
    wire [16:0] sh_ac = s_buf ? {1'b0, sa[15:0]} : s_mono ? {4'b1110, sa[12:0]} : {2'b10, sa[14:0]};
    wire is_shmc = qmio & ~q31 & (s_buf | s_mono | s_col);
    // ports that live in the Janus I/O page: port -> offset, following WinUAE
    reg [11:0] aioc; reg [3:0] aevc; reg aio_hitc; wire [15:0] p = sa[15:0];
    wire mono_p = m_mda & (p[15:4] == 12'h03B), col_p = m_cga & (p[15:4] == 12'h03D), com_p = jstat[0] & (p[15:3] == 13'h005F), lpt_p = jstat[1] & (p[15:3] == 13'h006F) & (p[2:0] < 3);
    always @* begin
        aio_hitc = is_io; aioc = 12'h01F; aevc = 0;
        if (mono_p & (p[3:0] < 8))       begin aioc = p[0] ? {7'b0010101, idx3b[3:0], 1'b1} : 12'h1FF; aevc = (p[0] & qwr) ? 4'd3 : 4'd0; end
        else if (mono_p & (p[3:0] == 8)) begin aioc = 12'h2FF; aevc = qwr ? 4'd3 : 4'd0; end
        else if (mono_p & (p[3:0] >= 11)) aioc = 12'h01F;
        else if (col_p & (p[3:0] < 8))   begin aioc = p[0] ? {7'b0010110, idx3d[3:0], 1'b1} : 12'h21F; aevc = (p[0] & qwr) ? 4'd4 : 4'd0; end
        else if (col_p & (p[3:0] == 8))  begin aioc = 12'h23F; aevc = qwr ? 4'd4 : 4'd0; end
        else if (col_p & (p[3:0] == 9))  begin aioc = 12'h25F; aevc = qwr ? 4'd4 : 4'd0; end
        else if (col_p & (p[3:0] == 13)) begin aioc = 12'h29F; aevc = qwr ? 4'd4 : 4'd0; end
        else if (col_p & (p[3:0] >= 14)) aioc = 12'h01F;
        else if (com_p) case (p[2:0])
            0: begin aioc = fcr80 ? 12'h07F : qwr ? 12'h07D : 12'h09D; aevc = 4'd7; end
            1: aioc = fcr80 ? 12'h09F : qwr ? 12'h0BD : 12'h0DD;
            2: aioc = qwr ? 12'h01F : 12'h0FF;
            3: aioc = qwr ? 12'h11F : 12'h01F;
            4: aioc = qwr ? 12'h13F : 12'h01F;
            5: aioc = qwr ? 12'h01F : 12'h15F;
            6: aioc = qwr ? 12'h01F : 12'h17F;
            default: aioc = 12'h01F;
        endcase
        else if (lpt_p) case (p[1:0])
            0: aioc = 12'h19F;
            1: aioc = qwr ? 12'h19F : 12'h1BF;
            default: begin aioc = qwr ? 12'h1DF : 12'h19F; aevc = 4'd6; end
        endcase
        else if (p == 16'h0062)          begin aioc = 12'h03F; aevc = qwr ? 4'd8 : 4'd0; end
        else aio_hitc = 0;
    end
    reg [11:0] aio; reg [3:0] aev; reg aio_hit, is_shm, retr, both, isloc, sh_cp; reg [16:0] sh_a;
    always @(posedge clk) begin
        aio <= aioc; aev <= aevc; aio_hit <= aio_hitc; is_shm <= is_shmc; sh_a <= sh_ac; retr <= retrc; sh_cp <= (sh_ac[16:14] != 0) & ~(&sh_ac[16:13]);
        both <= &hb & ~(is_io & (byte0_loc | byte1_loc)); isloc <= is_io & ~aio_hitc & (((hb[0] ? byte0_loc : byte1_loc) & (p[15:8] == 0)));
    end
    wire retrc = is_io & ((mono_p & (p[3:0] == 10)) | (col_p & (p[3:0] == 10)));    // 3BA/3DA: made up here, as WinUAE does
    reg [9:0] line; reg [6:0] dot;                          // 262 lines of 76 timer ticks, 63.7 us
    always @(posedge clk) if (rst) begin line <= 0; dot <= 0; end
        else if (tick_pit) begin if (dot == 75) begin dot <= 0; line <= (line == 261) ? 10'd0 : line + 1'b1; end else dot <= dot + 1'b1; end
    reg vbl, hbl; always @(posedge clk) begin vbl <= line < 40; hbl <= dot < 14; end
    integer k; 
    // which local ports exist
    wire byte0_loc = loc({qa[15:2], h, 1'b0}), byte1_loc = loc({qa[15:2], h, 1'b1});
    function loc(input [15:0] x);                           // must be done by bytes: chipset, Janus ports
        loc = (x[15:8] == 0 && (x[7:4] == 0 || x[7:1] == 7'h10 || x[7:2] == 6'h10 || x[7:3] == 5'b01100 || x[7:1] == 7'h38 || x[7:4] == 8 ||
               x[7:0] == 8'h92 || x[7:1] == 7'h50 || x[7:5] == 3'b110 || x[7:1] == 7'h78)) || x[15:3] == 13'h005F || x[15:3] == 13'h006F ||
               x[15:4] == 12'h03B || x[15:4] == 12'h03D;
    endfunction
    wire [7:0] hbyte = hb[0] ? hd[7:0] : hd[15:8];

    // ---- who has the memory for DMA and the loader ----
    localparam B_CPU = 0, B_HOLD = 1, B_OFF = 2, B_DRV = 3, B_ACC = 4, B_ACC2 = 5, B_REL = 6, B_ON = 7;
    reg [3:0] bs; reg boff_q; reg [3:0] hw; reg vecph; reg is_ld; reg [3:0] rstcnt; reg [7:0] rcnt; reg dack_l;
    assign ld_ack = m_done & is_ld; reg m_done;
    wire mem_we = is_ld ? ld_we : m_we; wire [24:0] ma = is_ld ? ld_a : {1'b0, m_addr}; wire [1:0] mb = is_ld ? 2'b11 : m_be; wire [15:0] mw = is_ld ? ld_w : m_wd;
    wire m_low = (ma[24:16] < 9'h00A), m_ext = (ma[24:20] != 0) & ({1'b0, ma[24:23]} < banks);
    wire m_ok = is_ld | m_low | m_ext;
    wire room = (st == IDLE) & ~cpu_reset & (bs == B_CPU) & cpu_boff_n & boff_q & ~want;    // a cycle may begin now; one that begins as BOFF# goes low comes again
    wire want_rst = ~loaded | ~alive | ~jr_ready | jr_reset;
    reg hello;                                              // tell the bridge once that this FPGA is awake
    reg swr, shut, ilock; wire want = m_req & ~m_ack & ~ilock;   // ilock: between the two halves of an interrupt acknowledge

    // ---- line cache (line_cache.v) ----
    // The first word of a burst comes from the SRAM in any case, and while it does the tag is looked up. On a hit the SRAM is switched off and the other three come from here,
    // one a clock (two at 40 MHz). On a miss all four are kept as they go past. A write of the 486's goes into a line that is here; DMA throws the line out.
    reg cb, fh; reg [1:0] wp, fk; wire lc_eq; wire lc_hit = (CACHE != 0) & cb & lc_eq; wire [31:0] lc_q;      // cb: a cycle for cacheable SRAM; fh: words are coming from the cache
    reg cw, tw, tv, wq = 0; reg [13:2] cwa; reg [3:0] cwb; reg [31:0] cwd; reg [13:4] ti; reg [24:14] tg; reg [13:4] sweep = 0;
    line_cache u_lc (.clk(clk), .a(qa), .n(wp), .hit(lc_eq), .q(lc_q), .d_we(cw), .d_a(cwa), .d_be(cwb), .d_d(cwd), .t_we(tw), .t_a(ti), .t_v(tv), .t_d(tg));
    wire taken = (st == RDY) & cb & ~fh;                    // the 486 has just taken a word from the SRAM, or given one
    always @(posedge clk) begin
        wq <= taken & qwr & at40; if (taken) begin cwd <= li; cwa <= {qa[13:4], qa[3:2] ^ fk}; cwb <= qwr ? pend : 4'b1111; end cw <= 0; tw <= 0; tg <= qa[24:14]; ti <= qa[13:4]; tv <= 0; sweep <= sweep + 1'b1;
        if (~loaded) begin ti <= sweep; tw <= 1; end        // after a reset of the card: nothing is here
        else if ((bs == B_ACC) & mem_we & m_ok) begin ti <= ma[13:4]; tw <= 1; end
        else if (taken & qwr & ~at40 | wq) cw <= lc_hit;         // at 40 MHz the tag is out a clock later
        else if ((st == BURST) & cb & ~bwait) begin cw <= 1; tw <= (fk == 1); end      // more words are to come: the first puts out the line that was here
        else if (taken & (fk == 3)) begin cw <= 1; tw <= 1; tv <= 1; end               // the fourth: a line again
    end

    // ---- data out: what is in od and od_oe after the next clock edge ----
    always @* begin
        od_n = od; oe_n = od_oe;
        case (st)
        IDLE: if (bs != B_ACC & bs != B_ACC2) oe_n = 0;                     // after the cache's last word a clock later than BRDY#: BLAST# need not reach the pads. Nobody else drives before then
        RDY:  if (fh) od_n = lc_q; else oe_n = 0;
        LC:   begin od_n = lc_q; oe_n = 1; end
        VC:   begin if (n == 0) begin od_n = v_cq; oe_n = 1; end if (n == 1 & ~v_same) oe_n = 0; end
        DONE: begin od_n = qd; oe_n = ~qwr; end
        default: ;
        endcase
        if (bs == B_DRV) begin od_n = {2{mw}}; oe_n = mem_we; end
        if (bs == B_ACC2 & dack_l) oe_n = 0;
        if (rst) oe_n = 0;
    end

    always @(posedge clk)
        if (rst) begin
            st <= IDLE; cpu_reset <= 1; cpu_boff_n <= 1; cpu_brdy_n <= 1; cpu_ken_n <= 0; cpu_eads_n <= 1; cpu_a20m_n <= 1; vecph <= 1; hw <= 0; fast <= 0; abuf_to_cpu <= 0; db_off <= 1; dbuf_to_cpu <= 0;
            sr_oe_n <= 1; own <= 1; oa <= 0; obe <= 0; we_p <= 0; lk_v <= 0; lk_d <= 0; lk_busy <= 0; lk_cpu <= 0;
            io_a <= 0; io_rd <= 0; io_wr <= 0; io_d <= 0; inta <= 0; bs <= B_OFF; boff_q <= 1; ilock <= 0; v_sel <= 0; v_take <= 0; vp <= 0; vfw <= 0; spk_s <= 0; is_ld <= 0; m_done <= 0; m_ack <= 0; m_rd <= 0; i_ack <= 0;
            rcnt <= 0; cold <= 1; swr <= 0; shut <= 0; pend <= 0; qd <= 0; n <= 0; idx3b <= 0; idx3d <= 0; fcr80 <= 0; step16 <= 0; stepodd <= 0;
            qa <= 0; q31 <= 0; qwr <= 0; qdc <= 0; qmio <= 0; qlk <= 0; dack_l <= 0; ka <= 0; bwait <= 0; cb <= 0; fh <= 0; wp <= 0; fk <= 0; ads_q <= 1; room_q <= 0; pinc <= 0; cp_nx <= 0; hello <= 1;
        end else begin
            if (key_ack) ka <= 1; pinc <= 0;
            cpu_eads_n <= 1; cpu_a20m_n <= a20 | vecph; io_rd <= 0; io_wr <= 0; inta <= 0; m_done <= 0; m_ack <= 0; i_ack <= 0; shut <= 0;
            boff_q <= cpu_boff_n; ads_q <= cpu_ads_n; room_q <= room & ~late; v_sel <= 0; v_take <= 0; if (vfw != 0) vfw <= vfw - 1'b1; if (lk_v & lk_rdy) lk_v <= 0;

            // ---- 486 side ----
            case (st)
            IDLE: begin dbuf_to_cpu <= 0; qa <= la;             // always: these sit beside their pins (tools/pin_regs.py), too far off for ADS# to reach them in time
                if (at40 ? late : (~cpu_ads_n & room)) begin
                q31 <= cpu_a31; qwr <= cpu_wr; qdc <= cpu_dc; qmio <= cpu_mio; qlk <= ~cpu_lock_n; pend <= ~lbe_n; n <= 0; cb <= 0; fh <= 0; wp <= 1; fk <= 0;
                dbuf_to_cpu <= ~cpu_wr; db_off <= 0; sr_oe_n <= cpu_wr;   // any read: it is not known yet if it is for the SRAM, and the fewer lines looked at here the better
                st <= CHK;
                if (quick) begin st <= RDY; cpu_brdy_n <= 0; we_p <= ~we_p; cb <= 1; fast <= 1; vecph <= 0; end
            end end
            CHK: begin
                fast <= hit; if (~q31) vecph <= 0;           // A20M# stays off until the 486 has left the reset vector
                if (v_hit) begin                             // written data stand on the bus in the clock of BRDY#; the video chip and the copy take them there
                    cpu_ken_n <= 1; sr_oe_n <= 1;
                    if (qwr & vok_r) begin v_sel <= 1; v_take <= 1; cpu_brdy_n <= 0; st <= RDY; end
                    else st <= (v_cand & ~vp) ? VC : VW;
                end else if (hit & (~rom_hit | qwr)) begin            // the ROM copy takes no writes
                    st <= RDY; cpu_brdy_n <= 0; if (qwr & ~rom_hit) we_p <= ~we_p; cb <= ~rom_hit;
                end else if (hit) begin cpu_ken_n <= 1; st <= ROM; end
                else begin cpu_ken_n <= 1; sr_oe_n <= 1; st <= CAPT; end
            end
            ROM: if (at40 & ~bwait) bwait <= 1; else begin cpu_brdy_n <= 0; st <= RDY; end       // KEN# must be seen high a clock before BRDY#; at 40 MHz BLAST# needs one more to follow it
            RDY: begin                                       // the 486 has just sampled BRDY#
                bwait <= 0;
                cpu_brdy_n <= 1; fk <= fk + 1'b1; if (fh) wp <= wp + 1'b1;
                if (~cpu_blast_n) begin db_off <= 1; sr_oe_n <= 1; cpu_ken_n <= 0; st <= IDLE; end
                else if (fh) begin if (at40) st <= LC2; else cpu_brdy_n <= 0; end      // the next word, at once
                else if (lc_hit & (fk == 0)) begin sr_oe_n <= 1; wp <= 2; st <= LC; end      // the second word is out of the cache by now, the third is fetched
                else st <= fast ? BURST : NEXT;
            end
            LC: begin wp <= at40 ? 2 : 3; fh <= 1; if (at40) st <= LC2; else begin cpu_brdy_n <= 0; st <= RDY; end end
            LC2: begin cpu_brdy_n <= 0; st <= RDY; end       // at 40 MHz a word needs two clocks from here to the 486
            BURST: if (at40 & ~bwait) bwait <= 1; else begin cpu_brdy_n <= 0; st <= RDY; end      // 50 ns is too little for the next word at 40 MHz: 75
            NEXT: if (at40 & ~bwait) bwait <= 1; else begin qa[3:2] <= la[3:2]; pend <= ~lbe_n; n <= 0; cp_nx <= 1; st <= v_hit ? CHK : CAPT; end    // more of a burst that is not from SRAM
            CAPT: begin
                cp_nx <= 0;
                if (cp_hit & ~cp_nx) begin                   // from the copy, once the 486's own writes are all in it
                    if ((owr == 0) & (&oz)) begin qd <= cq; st <= DONE; end
                end else begin
                n <= n + 1'b1;                               // write data is good at the first of these; two clocks for the reset vector
                if (n == 1) begin
                    n <= 0; if (qwr) qd <= li; else qd <= 32'hFFFFFFFF;
                    if (~qmio & ~qdc & ~qwr) st <= INTA;
                    else if (~qmio & ~qdc) begin shut <= pend[0]; st <= DONE; end    // special cycle: BE0# is shutdown
                    else if (qmio & (q31 | qa[24])) begin if (~qwr & q31 & (&qa[23:18])) qd <= rvq; st <= DONE; end   // no ISA above 16 MB
                    else st <= PRE;
                end
                end
            end
            VC: begin                                        // from the copy: its word is out a clock before BRDY#, as in DONE
                n <= n + 1'b1;
                if (n == 1) begin n <= 0; if (v_same) begin cpu_brdy_n <= 0; st <= RDY; end else st <= VW; end
            end
            VW: begin                                        // wait for room, or for the answer of a read that was broken off
                if (vok_r) begin v_sel <= 1; n <= 0; if (qwr) begin v_take <= 1; cpu_brdy_n <= 0; st <= RDY; end else st <= VWAIT; end
            end
            VWAIT: begin                                     // v_ok tells of this read from the third clock on. An answer kept back comes at once
                if (n != 3) n <= n + 1'b1;
                if (vp ? (n == 2) : (n >= 2) & vok_r) begin v_take <= 1; vp <= 0; cpu_brdy_n <= 0; st <= RDY; end
            end
            INTA: begin                                      // the second cycle has A2 low and takes the vector
                ilock <= qa[2]; if (~qa[2]) begin qd <= {24'hFFFFFF, vec}; inta <= 1; end
                st <= DONE;
            end
            PRE: if (pend == 0) st <= DONE; else begin n <= n + 1'b1; if (n == 1) begin st <= STEP; n <= 0; end end
            STEP: begin
                    step16 <= both; stepodd <= ~hb[0]; n <= 0;
                    if (retr) begin for (k = 0; k < 4; k = k + 1) if (k == {h, ~hb[0]}) qd[8*k +: 8] <= qwr ? hbyte : {4'h0, vbl, 2'b00, vbl | hbl}; pend[{h, ~hb[0]}] <= 0; st <= PRE; end
                    else if (isloc) begin
                        io_a <= p; io_d <= hbyte; st <= CHIP;
                    end else if (is_shm & sh_cp & qwr & ~qlk) begin           // sent off, not waited for
                        if (~lk_busy & ~lk_v & ~(i_req & ~i_ack) & (owr < 8) & ~pinc) begin
                            lk_v <= 1; pinc <= 1; lk_d <= {4'd8, 7'd0, sh_a[16:1], 1'b0, hb, both ? hd : {2{hbyte}}, s_mono ? 4'd1 : s_col ? 4'd2 : 4'd0, 3'd0};
                            if (both) begin if (h) pend[3:2] <= 0; else pend[1:0] <= 0; end else pend[{h, ~hb[0]}] <= 0;
                            st <= PRE;
                        end
                    end else if (~lk_busy & ~lk_v & ~(i_req & ~i_ack)) begin
                        lk_busy <= 1; lk_cpu <= 1; lk_v <= 1; st <= LINK;
                        if (is_shm)       lk_d <= {4'd5 - {3'd0, ~qwr}, 7'd0, sh_a[16:1], 1'b0, hb, both ? hd : {2{hbyte}}, qlk ? 4'd9 : (qwr & s_mono) ? 4'd1 : (qwr & s_col) ? 4'd2 : 4'd0, 3'd0};   // 9: half of a locked pair
                        else if (aio_hit) lk_d <= {4'd5 - {3'd0, ~qwr}, 7'd0, 5'b11110, aio[11:1], 1'b0, 2'b10, {2{hbyte}}, aev, 3'd0};
                        else              lk_d <= {{2'b00, is_io, qwr}, is_io ? 8'h00 : sa[23:16], sa[15:1], 1'b0, both ? 2'b11 : hb[0] ? 2'b01 : 2'b10, both ? hd : {2{hbyte}}, 7'd0};
                        if (aio_hit & qwr) begin
                            if (mono_p & (p[3:0] < 8) & ~p[0]) idx3b <= {8'd0, hbyte};
                            if (col_p & (p[3:0] < 8) & ~p[0])  idx3d <= {8'd0, hbyte};
                            if (com_p & (p[2:0] == 4)) fcr80 <= hbyte[7];
                        end
                    end
                end
            CHIP: begin
                n <= n + 1'b1;
                if (n == 0) io_wr <= qwr;
                if (n == 3) begin
                    io_rd <= ~qwr; if (~qwr) for (k = 0; k < 4; k = k + 1) if (k == {h, stepodd}) qd[8*k +: 8] <= io_q;
                    pend[{h, stepodd}] <= 0; st <= PRE; n <= 0;
                end
            end
            LINK: if (resp & lk_cpu) begin
                lk_busy <= 0; st <= PRE; n <= 0;
                if (step16) begin if (~qwr) begin if (h) qd[31:16] <= resp_d; else qd[15:0] <= resp_d; end if (h) pend[3:2] <= 0; else pend[1:0] <= 0; end
                else begin if (~qwr) for (k = 0; k < 4; k = k + 1) if (k == {h, stepodd}) qd[8*k +: 8] <= (stepodd | aio_hit) ? resp_d[15:8] : resp_d[7:0]; pend[{h, stepodd}] <= 0; end
            end
            DONE: begin                                      // read data out, then BRDY# for one clock
                if (od_oe | qwr) begin cpu_brdy_n <= 0; st <= RDY; end
            end
            default: st <= IDLE;
            endcase

            // ---- DMA to and from the ISA bus ----
            if (i_req & ~i_ack & ~lk_busy & ~lk_v) begin          // in STEP too: there the 486 holds back as long as DMA asks, and both would wait for ever
                lk_busy <= 1; lk_cpu <= 0; lk_v <= 1;
                lk_d <= {i_we ? 4'd7 : 4'd6, 21'd0, i_ch, 2'b11, i_wd, i_tc, 6'd0};
            end
            else if (ka & ~lk_busy & ~lk_v & (st != STEP)) begin        // tell the Amiga its key was read
                ka <= 0; lk_v <= 1; lk_d <= {4'd9, 42'd0, 4'd5, 3'd0};     // no answer comes back; lk_v holds the next one off
            end
            else if (hello & ~lk_v & (st != STEP)) begin hello <= 0; lk_v <= 1; lk_d <= {4'd11, 49'd0}; end
            else if ((spk != spk_s) & ~lk_v & (st != STEP)) begin spk_s <= spk; lk_v <= 1; lk_d <= {4'd10, 48'd0, spk}; end          // the speaker is on the bridge FPGA
            if (resp & ~lk_cpu) begin lk_busy <= 0; i_ack <= 1; end

            // ---- memory owner ----
            case (bs)
            B_CPU: begin
                own <= 0; abuf_to_cpu <= 0; hw <= 0;
                if (want & ~cpu_reset & boff_q & (st == IDLE) & ~late) begin cpu_boff_n <= 0; is_ld <= 0; bs <= B_HOLD; end
                if (want & ~cpu_reset & boff_q & ((st == VW & ~qwr & ~vok_r) | (st == VWAIT & ~vp & (n == 3) & ~vok_r))) begin       // a slow read is broken off; the 486 will begin it again
                    if (st == VWAIT) begin v_sel <= 1; vp <= 1; end
                    db_off <= 1; cpu_ken_n <= 0; st <= IDLE; cpu_boff_n <= 0; is_ld <= 0; bs <= B_HOLD;
                end
            end
            B_HOLD: begin                                    // the 486 floats a clock later: turn the address buffers round
                hw <= hw + 1'b1; if (hw == 1) abuf_to_cpu <= 1;
                if (hw == 13) bs <= B_OFF;                   // DMA: EADS# needs A30 and A31, which take time to fall
            end
            B_OFF: begin                                     // also the resting state while the 486 is in reset
                if (cpu_reset & vp) begin                    // an answer nobody waits for any more is thrown away
                    sr_oe_n <= 1; if (vok_r & (vfw == 0)) begin v_sel <= 1; vp <= 0; vfw <= 7; end
                end else if (cpu_reset & (vfw != 0)) ;
                else if (cpu_reset) begin
                    is_ld <= ld_req; own <= 1; sr_oe_n <= 1;
                    if (ld_req & ~m_done) bs <= B_DRV;
                    else if (m_req & ~m_ack & ~ld_req) bs <= B_DRV;
                    else if (~want_rst & (&rcnt) & ~ld_req) begin own <= 0; bs <= B_ON; end
                end else bs <= B_DRV;
            end
            B_DRV: begin
                own <= 1; oa <= ma; obe <= ma[1] ? {mb, 2'b00} : {2'b00, mb}; 
                sr_oe_n <= mem_we; bs <= B_ACC; dack_l <= 0;
            end
            B_ACC: begin if (mem_we & m_ok) begin we_p <= ~we_p; cpu_eads_n <= cpu_reset; end bs <= B_ACC2; end
            B_ACC2: begin
                dack_l <= 1;
                if (dack_l) begin
                    m_rd <= ~m_ok ? 16'hFFFF : ma[1] ? li[31:16] : li[15:0];
                    m_done <= 1; m_ack <= ~is_ld; sr_oe_n <= 1; bs <= B_REL;
                end
            end
            B_REL: begin if (cpu_reset) bs <= B_OFF; else begin own <= 0; bs <= B_ON; end end
            B_ON: begin abuf_to_cpu <= 0; if (~abuf_to_cpu) begin cpu_boff_n <= 1; bs <= B_CPU; end end
            endcase

            // ---- reset ----
            if (sw_reset | shut) swr <= 1;                    // keyboard controller, port 92, triple fault
            if (cpu_reset) begin
                cold <= want_rst; swr <= 0; vecph <= 1; ilock <= 0;
                if (want_rst) rcnt <= 0; else if (~&rcnt) rcnt <= rcnt + 1'b1;
                if (~want_rst & (&rcnt) & (bs == B_CPU) & ~own) cpu_reset <= 0;
            end else if ((want_rst | swr) & (bs == B_CPU) & ((st == IDLE & ~late) || st == DONE) & ~want & cpu_boff_n) begin
                cpu_reset <= 1; rcnt <= 0; bs <= B_OFF; db_off <= 1; sr_oe_n <= 1; cpu_brdy_n <= 1; cpu_ken_n <= 0; st <= IDLE; cpu_boff_n <= 1;
            end
        end

endmodule

// 128 KB as 32K x 32: written a word at a time, read a whole 486 word at once
module janus_copy (input wire clk, we, input wire [1:0] be, input wire [16:1] wa, input wire [15:0] wd, input wire [16:2] ra, output wire [31:0] q);
    genvar g;
    generate for (g = 0; g < 4; g = g + 1) begin : lane
        (* ram_style = "block", no_rw_check *) reg [7:0] m [0:32767]; reg [7:0] o; assign q[8*g +: 8] = o;
        always @(posedge clk) begin if (we & be[g & 1] & (wa[1] == g[1])) m[wa[16:2]] <= wd[8*(g & 1) +: 8]; o <= m[ra]; end
    end endgenerate
endmodule
`default_nettype wire
