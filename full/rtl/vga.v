// VGA for the CPU FPGA: the registers, the planar memory logic and the feed to the Pico 2 that makes the
// HDMI signal. The 256 KB of video memory are hidden parts of the SRAM (A0000, B0000, D0000 and E0000,
// 64 KB each); one 32-bit word there holds the same byte of all four planes. The word for plane offset o
// is number {o[1:0], o[15:2]}, which puts the 256-colour screen of the BIOS, in chain-4, exactly where
// the 486 addresses it: those cycles go straight to the SRAM at full speed (fast, below).
//
// Other writes are worked out as they come, with the registers and latches of that moment, and wait in a
// queue of 32 SRAM words. The bus is taken for many at once: at 16 words, after 128 quiet clocks, before a
// read, or when a scan has the bus anyway.
//
// The Pico is not sent every write. A bit for every word says that it has changed; a scan goes round the
// bits and sends the changed words, 16 at most at a time, as they are by then. What is overwritten
// before it was sent is never sent. A slower scan sends everything about twice a second, so the Pico may
// start late or miss something. A new start address waits until all earlier changes have gone out.
//
// Words to the Pico, 32 bits. cc is a check: the XOR of all bit pairs of the word is 01.
//   10 cc 1111 nnnnnnnn aaaaaaaaaaaaaaaa      then n+1 words for plane offsets a, a+4, a+8, ... and, if
//                                             n > 0, the XOR of those words. With n = 0, cc is over both words.
//   11 cc 0 rrrrrrrrr dddddddddddddddddd      register r = d
// Registers: 000 sequencer, 008 misc output, 009 pixel mask, 010 graphics controller, 020 CRTC,
// 040 attributes, 055 display enable (bit 5 of the 3C0 index), 060 always 1, 100-1FF palette (6-6-6 bits).
`default_nettype none
module vga (
    input  wire        clk, clk50, rst, on,
    // register port, as in chipset.v: q is right two clocks after a; rd or wr for one clock
    input  wire [15:0] a, input wire rd, wr, input wire [7:0] d, output reg [7:0] q, output wire hit, col,      // col: the ports are 3Dx, not 3Bx
    // a memory cycle of the 486: start for one clock while ready
    input  wire        start, op_wr, input wire [16:2] op_a, input wire [3:0] op_be, input wire [31:0] op_d,
    output wire        ready, output reg [31:0] op_q, output reg op_done,        // op_done: read data is in op_q
    output wire [1:0]  win, output wire mem_on,                                  // graphics register 6 bits 3-2
    // chain-4 with all planes on, A0000-AFFFF: the 486 may use the SRAM directly and says so here. A read
    // loads the latches of the bytes it asked for only; a real VGA loads all four.
    output reg         fast, input wire fast_wr, fast_rd, input wire [15:2] fast_a, input wire [3:0] fast_be, input wire [31:0] fast_d,
    // the SRAM: request it, then drive it while granted, and let go
    input  wire        at40, output wire breq, input wire bgnt, output reg brel,
    output wire [19:2] b_a, output wire [3:0] b_be, output wire [31:0] b_d, output wire b_drv, b_rd, b_we, input wire [31:0] b_q,
    // words for the Pico
    output reg         tx_v, output reg [31:0] tx_d, input wire tx_ack
);
    // ---- registers ----
    reg [7:0] cr [0:31]; reg [7:0] sr [0:7]; reg [7:0] gr [0:15]; reg [5:0] ar [0:31]; reg [7:0] misc, pmask, ar10;
    reg [2:0] si; reg [3:0] gi; reg [4:0] ci; reg [4:0] ai; reg aff, pas; reg [7:0] dr, dw; reg [1:0] dc; reg dmode; reg [11:0] dacc; integer i;
    reg [17:0] pal [0:255]; reg [17:0] pq; always @(posedge clk) pq <= pal[dr];
    assign col = misc[0]; wire s3c = (a[15:4] == 12'h3C) & (a[3:0] != 3) & (a[3:0] != 11) & (a[3:0] != 13);
    wire scr = (a[15:4] == (col ? 12'h3D : 12'h3B)) & ((a[3:1] == 2) | (a[3:0] == 10));
    assign hit = on & (s3c | scr); wire [3:0] p = a[3:0];
    wire vr, de; reg vr1, vr2, de1, de2; always @(posedge clk) begin {vr2, vr1} <= {vr1, vr}; {de2, de1} <= {de1, de}; end
    reg flip; reg rp_v; reg [8:0] rp_r; reg [17:0] rp_d;               // register change for the queue
    assign win = gr[6][3:2]; assign mem_on = on & misc[1];
    always @(posedge clk)
        if (rst) begin
            for (i = 0; i < 32; i = i + 1) begin cr[i] <= 0; ar[i] <= 0; end for (i = 0; i < 8; i = i + 1) sr[i] <= 0; for (i = 0; i < 16; i = i + 1) gr[i] <= 0;
            misc <= 0; pmask <= 8'hFF; si <= 0; gi <= 0; ci <= 0; ai <= 0; aff <= 0; pas <= 0; dr <= 0; dw <= 0; dc <= 0; dmode <= 0; dacc <= 0; q <= 8'hFF; rp_v <= 0; flip <= 0; rp_r <= 0; rp_d <= 0; ar10 <= 0;
        end else begin
            rp_v <= 0; flip <= 0; rp_d <= {10'd0, d};
            if (wr & scr & ~p[3]) begin
                if (~p[0]) ci <= d[4:0];
                else begin
                    if (~cr[17][7] | (ci > 7)) begin cr[ci] <= d; rp_v <= (ci[4:1] != 6); flip <= (ci[4:1] == 6); end
                    else if (ci == 7) begin cr[7][4] <= d[4]; rp_v <= 1; rp_d <= {10'd0, cr[7][7:5], d[4], cr[7][3:0]}; end
                    rp_r <= {4'b0001, ci};
                end
            end
            if (rd & scr & p[3]) aff <= 0;
            if (wr & s3c) case (p)
                0: begin aff <= ~aff; if (~aff) begin ai <= d[4:0]; pas <= d[5]; rp_v <= (pas != d[5]); rp_r <= 9'h055; rp_d <= d[5]; end
                         else begin if (ai == 16) ar10 <= d; else ar[ai] <= d[5:0]; rp_v <= 1; rp_r <= {4'b0010, ai}; end end
                2: begin misc <= d; rp_v <= 1; rp_r <= 9'h008; end
                4: si <= d[2:0];
                5: begin sr[si] <= d; rp_v <= 1; rp_r <= {6'd0, si}; end
                6: begin pmask <= d; rp_v <= 1; rp_r <= 9'h009; end
                7: begin dr <= d; dc <= 0; dmode <= 1; end
                8: begin dw <= d; dc <= 0; dmode <= 0; end
                9: if (dc == 2) begin dc <= 0; dw <= dw + 1'b1; rp_v <= 1; rp_r <= {1'b1, dw}; rp_d <= {dacc, d[5:0]}; end
                   else begin dc <= dc + 1'b1; dacc <= {dacc[5:0], d[5:0]}; end
                14: gi <= d[3:0];
                15: begin gr[gi] <= d; rp_v <= 1; rp_r <= {5'b00001, gi}; end
                default: ;
            endcase
            if (rd & s3c & (p == 9)) begin if (dc == 2) begin dc <= 0; dr <= dr + 1'b1; end else dc <= dc + 1'b1; end
            if (scr) q <= p[3] ? {4'd0, vr2, 2'b00, ~de2} : p[0] ? cr[ci] : {3'd0, ci};
            else case (p)
                0: q <= {2'd0, pas, ai}; 1: q <= (ai == 16) ? ar10 : {2'd0, ar[ai]}; 2: q <= 8'h10; 4: q <= {5'd0, si}; 5: q <= sr[si]; 6: q <= pmask;
                7: q <= {6'd0, {2{dmode}}}; 8: q <= dw; 9: q <= {2'd0, (dc == 0) ? pq[17:12] : (dc == 1) ? pq[11:6] : pq[5:0]};
                12: q <= misc; 14: q <= {4'd0, gi}; 15: q <= gr[gi]; default: q <= 8'hFF;
            endcase
        end
    always @(posedge clk) if (rp_v & rp_r[8]) pal[rp_r[7:0]] <= rp_d;

    // ---- what 3DA shows: lines of 31.78 us, as many as the CRTC asks for. The Pico's own frames are not in step with this ----
    reg [10:0] hc = 0; reg [9:0] vc = 0; reg [9:0] vt = 449, vs = 412, vd = 400; reg vr50 = 0, de50 = 0;
    wire [9:0] vt_c = {cr[7][5], cr[7][0], cr[6]};
    always @(posedge clk50) begin
        if (hc == 1588) begin hc <= 0; vc <= (vc >= vt) ? 10'd0 : vc + 1'b1; end else hc <= hc + 1'b1;
        if (vt_c > 300) begin vt <= vt_c + 1'b1; vs <= {cr[7][7], cr[7][2], cr[16]}; vd <= {cr[7][6], cr[7][1], cr[18]}; end
        else begin vt <= 448; vs <= 412; vd <= 399; end
        vr50 <= (vc >= vs) & (vc < vs + 2); de50 <= (vc <= vd) & (hc < 1271);
    end
    assign vr = vr50, de = de50;

    // ---- queue of finished words; bit 32 marks the first of a packet ----
    reg [32:0] fm [0:1023]; reg [9:0] fw, fr; wire [9:0] fn = fw - fr; reg f_we; reg [32:0] f_d; wire f_room = (fn < 960);
    function [1:0] fold(input [31:0] x); fold = {^(x & 32'hAAAAAAAA), ^(x & 32'h55555555)}; endfunction
    function [32:0] regw(input [8:0] n, input [17:0] v); regw = {3'b111, fold({14'd0, v} ^ {5'd0, n, 18'd0} ^ 32'hC0000000) ^ 2'b01, 1'b0, n, v}; endfunction
    reg rh; reg [8:0] rh_r; reg [17:0] rh_d;                 // a register change waits here while memory uses the queue

    // ---- memory cycles, one byte (or word, or all four in chain-4) at a time; also the scans ----
    localparam E_IDLE = 0, E_GNT = 1, E_PICK = 2, E_SET = 4, E_WE = 5, E_R0 = 6, E_R1 = 7, E_R2 = 8, E_REL = 9, E_HEAD = 10, E_S0 = 11, E_S1 = 12, E_ONE = 13, E_SUM = 14;
    reg [3:0] es; reg busy, scan; reg [16:2] ea; reg [3:0] left, now; reg [31:0] lat;
    reg [15:0] off;
    wire ch4 = sr[4][3], oew = ~sr[4][2], oer = gr[5][4];
    wire [1:0] ln = left[0] ? 2'd0 : left[1] ? 2'd1 : left[2] ? 2'd2 : 2'd3; wire hh = (left[1:0] == 0);
    wire [15:0] abase = {ea[15] & ~win[1], ea[14:2], 2'b00};

    // ---- writes: a piece a clock, through the planar logic into the queue ----
    reg fe_v; reg [16:2] fa; reg [3:0] fl; reg [31:0] fd; reg p1_v; reg [15:0] p1_o; reg [31:0] host, alu; reg [3:0] wbe;
    reg [51:0] qm [0:31]; reg [5:0] qw, qr; wire [5:0] qn = qw - qr; wire [51:0] qh = qm[qr[4:0]]; reg [7:0] qt; wire qpop = (es == E_WE);
    wire drain = (qn >= 16) | ((qn != 0) & qt[7]);
    wire [1:0] fln = fl[0] ? 2'd0 : fl[1] ? 2'd1 : fl[2] ? 2'd2 : 2'd3; wire fhh = (fl[1:0] == 0); wire [15:0] fbase = {fa[15] & ~win[1], fa[14:2], 2'b00};
    wire [3:0] frest = ch4 ? 4'd0 : oew ? (fhh ? 4'd0 : fl & 4'b1100) : fl & ~(4'd1 << fln);
    always @(posedge clk) begin
        if (p1_v & (wbe != 0)) qm[qw[4:0]] <= {p1_o, wbe, alu};
        if (rst) begin fe_v <= 0; fa <= 0; fl <= 0; fd <= 0; p1_v <= 0; p1_o <= 0; host <= 0; wbe <= 0; qw <= 0; qr <= 0; qt <= 0; end
        else begin
            if (start & op_wr) begin fe_v <= 1; fa <= op_a; fl <= op_be; fd <= op_d; end
            else if (fe_v) begin fl <= frest; if (frest == 0) fe_v <= 0; end
            p1_v <= fe_v & (fl != 0);
            if (ch4) begin p1_o <= fbase; host <= fd; wbe <= fl & sr[2][3:0]; end
            else if (oew) begin p1_o <= fbase | {14'd0, fhh, 1'b0}; host <= {2{fhh ? fd[31:16] : fd[15:0]}}; wbe <= sr[2][3:0] & {2{fhh ? fl[3:2] : fl[1:0]}}; end
            else begin p1_o <= fbase | fln; host <= {4{fd[8*fln +: 8]}}; wbe <= sr[2][3:0]; end
            if (p1_v & (wbe != 0)) begin qw <= qw + 1'b1; qt <= 0; end else if (~qt[7]) qt <= qt + 1'b1;
            if (qpop) qr <= qr + 1'b1;
        end
    end

    always @(posedge clk) fast <= mem_on & ch4 & (sr[2][3:0] == 4'hF) & ~win[1] & ~busy & ~start & ~fe_v & ~p1_v & (qn == 0);

    // ---- one bit for each word, 16 to a block, numbered as in the SRAM. One operation a clock: read, then write ----
    (* ram_style = "block" *) reg [15:0] dm [0:4095]; reg [15:0] dq; reg [11:0] sp;
    reg s_v; reg [15:0] s_p;                                 // a word that has changed
    reg o_v, o_set, o_all; reg [11:0] o_a; reg [3:0] o_b;    // second step
    reg bk_v; reg [11:0] bk_a; reg [15:0] bk_m;              // a block to be sent
    reg [15:0] pace; reg [11:0] sa; reg due; reg [12:0] since; reg [12:0] clean; reg fl_v, fl_go;
    wire [11:0] n_a = s_v ? s_p[15:4] : due ? sa : sp; wire n_ok = ~(o_v & (o_a == n_a));       // not while the same block is being written
    wire n_scan = ~s_v & on & ~bk_v & ~(o_v & ~o_set) & n_ok;
    always @(posedge clk) begin
        dq <= dm[n_a];
        if (o_v & (o_set | o_all | (dq != 0))) dm[o_a] <= o_set ? dq | (16'd1 << o_b) : 16'd0;
    end
    integer k0; initial for (k0 = 0; k0 < 4096; k0 = k0 + 1) dm[k0] = 0;
    reg p_we; reg [15:0] p_o;                                // from the planar logic: plane offset written
    reg quiet /*verilator public_flat_rd*/; always @(posedge clk) quiet <= clean[12] & (fn == 0) & ~w_v & ~tx_v & ~busy & ~fe_v & ~p1_v & (qn == 0) & ~s_v & ~bk_v & ~rh & ~fl_v & ~fl_go;
    reg bk_done;
    always @(posedge clk)
        if (rst) begin sp <= 0; s_v <= 0; s_p <= 0; o_v <= 0; o_set <= 0; o_all <= 0; o_a <= 0; o_b <= 0; bk_v <= 0; bk_a <= 0; bk_m <= 0; pace <= 0; sa <= 0; due <= 0; since <= 0; clean <= 0; fl_v <= 0; fl_go <= 0; end
        else begin
            pace <= pace + 1'b1; if (pace[11:0] == 0) due <= on;            // one block every 4096 clocks, whatever else goes on
            o_v <= 0; if (s_v & n_ok) s_v <= 0;
            if (s_v & n_ok) begin o_v <= 1; o_set <= 1; o_all <= 0; o_a <= n_a; o_b <= s_p[3:0]; end
            else if (n_scan) begin
                o_v <= 1; o_set <= 0; o_all <= due; o_a <= n_a;
                if (due) begin due <= 0; sa <= sa + 1'b1; end else begin sp <= sp + 1'b1; if (~since[12]) since <= since + 1'b1; if (~clean[12]) clean <= clean + 1'b1; end
            end
            if (o_v & ~o_set & (o_all | (dq != 0))) begin bk_v <= 1; bk_a <= o_a; bk_m <= o_all ? 16'hFFFF : dq; if (~o_all) clean <= 0; end
            if (bk_done) bk_v <= 0;
            if (fast_wr) begin s_v <= 1; s_p <= {2'b00, fast_a}; end
            else if (p_we) begin s_v <= 1; s_p <= {p_o[1:0], p_o[15:2]}; end
            if (fast_wr | p_we) clean <= 0;
            // a new start address goes out once the scan has been all the way round
            if (flip) begin fl_v <= 1; if (~fl_v) since <= 0; end
            else if (fl_v & since[12] & ~bk_v & ~o_v & ~fl_go) begin fl_v <= 0; fl_go <= 1; end
            if (fl_done) fl_go <= 0;
        end
    reg fl_done, fl_n;
    wire [3:0] lo = bk_m[0] ? 0 : bk_m[1] ? 1 : bk_m[2] ? 2 : bk_m[3] ? 3 : bk_m[4] ? 4 : bk_m[5] ? 5 : bk_m[6] ? 6 : bk_m[7] ? 7 : bk_m[8] ? 8 : bk_m[9] ? 9 : bk_m[10] ? 10 : bk_m[11] ? 11 : bk_m[12] ? 12 : bk_m[13] ? 13 : bk_m[14] ? 14 : 15;
    wire [3:0] hi = bk_m[15] ? 15 : bk_m[14] ? 14 : bk_m[13] ? 13 : bk_m[12] ? 12 : bk_m[11] ? 11 : bk_m[10] ? 10 : bk_m[9] ? 9 : bk_m[8] ? 8 : bk_m[7] ? 7 : bk_m[6] ? 6 : bk_m[5] ? 5 : bk_m[4] ? 4 : bk_m[3] ? 3 : bk_m[2] ? 2 : bk_m[1] ? 1 : 0;
    reg [3:0] si0, si1, sc; reg first, last; reg [31:0] sum; reg rh1; always @(posedge clk) rh1 <= rh;
    wire [31:0] head = {8'b10001111, 4'd0, si1 - si0, bk_a[9:0], si0, bk_a[11:10]};     // plane offset of the first word
    assign ready = ~busy & ~fe_v & (qn < 24); assign breq = (es == E_GNT);
    function [7:0] rot(input [7:0] x, input [2:0] n); rot = {x, x} >> n; endfunction
    function [7:0] fun(input [1:0] f, input [7:0] x, input [7:0] l); fun = (f == 0) ? x : (f == 1) ? (x & l) : (f == 2) ? (x | l) : (x ^ l); endfunction
    reg [7:0] hb, hr, m; integer j, jc, jr;
    always @* begin
        alu = 0; m = 0; hb = 0; hr = 0;
        for (j = 0; j < 4; j = j + 1) begin
            hb = host[8*j +: 8]; hr = rot(hb, gr[3][2:0]); m = gr[8];
            case (gr[5][1:0])
                0: hb = gr[1][j] ? {8{gr[0][j]}} : hr;
                1: hb = 0;
                2: hb = {8{hb[j]}};
                3: begin m = hr & gr[8]; hb = {8{gr[0][j]}}; end
            endcase
            alu[8*j +: 8] = (gr[5][1:0] == 1) ? lat[8*j +: 8] : (fun(gr[3][4:3], hb, lat[8*j +: 8]) & m) | (lat[8*j +: 8] & ~m);
        end
        if (ch4) alu = host;                                 // the 256-colour mode of the BIOS bypasses all that
    end
    reg [7:0] cmp; always @* begin cmp = 8'hFF; for (jc = 0; jc < 4; jc = jc + 1) if (gr[7][jc]) cmp = cmp & ~(b_q[8*jc +: 8] ^ {8{gr[2][jc]}}); end
    wire [3:0] work = busy ? E_PICK : scan ? E_HEAD : E_REL;
    // where it is in the SRAM
    wire wrs = (es == E_SET) | (es == E_WE); wire [15:0] wo = qh[51:36];
    wire [15:0] bo = wrs ? {wo[1:0], wo[15:2]} : scan ? {bk_a, sc} : {off[1:0], off[15:2]};
    assign b_a = {bo[15] ? {3'b110 | {2'b00, bo[14]}, ~bo[14]} : {3'b101, bo[14]}, bo[13:0]};
    assign b_be = wrs ? qh[35:32] : 4'b1111;
    assign b_d = qh[31:0], b_drv = wrs, b_we = (es == E_WE), b_rd = (es == E_R0) | (es == E_R1) | (es == E_S0) | (es == E_S1);
    reg more; reg [17:0] rf [0:511]; reg [17:0] rfq; reg s_reg; reg [8:0] sreg;        // copy of all registers for the slow scan
    always @(posedge clk) begin rfq <= rf[sreg]; if (rh) rf[rh_r] <= rh_d; end
    always @(posedge clk)
        if (rst) begin es <= E_IDLE; busy <= 0; scan <= 0; ea <= 0; left <= 0; now <= 0; lat <= 0; off <= 0; op_q <= 0; op_done <= 0; brel <= 0; more <= 0;
            sreg <= 0; f_we <= 0; f_d <= 0; rh <= 0; rh_r <= 0; rh_d <= 0; fw <= 0; s_reg <= 0; p_we <= 0; p_o <= 0; bk_done <= 0; fl_done <= 0; fl_n <= 0; si0 <= 0; si1 <= 0; sc <= 0; first <= 0; last <= 0; sum <= 0; end
        else begin
            op_done <= 0; brel <= 0; f_we <= 0; p_we <= 0; bk_done <= 0; fl_done <= 0;
            if (f_we) fw <= fw + 1'b1;
            if (rp_v) begin rh <= 1; rh_r <= rp_r; rh_d <= rp_d; end
            if (rh & ((es == E_IDLE) | (es == E_GNT) | (es == E_PICK))) begin f_we <= 1; f_d <= regw(rh_r, rh_d); rh <= rp_v; end
            if (start & ~op_wr) begin busy <= 1; ea <= op_a; left <= op_be; end
            if (fast_rd) for (jr = 0; jr < 4; jr = jr + 1) if (fast_be[jr]) lat[8*jr +: 8] <= fast_d[8*jr +: 8];
            case (es)
                E_IDLE: begin
                    if (rh | rp_v) ;
                    else if (fl_go & ~fl_done) begin rh <= 1; rh_r <= {8'h16, fl_n}; rh_d <= cr[{4'd6, fl_n}]; fl_n <= ~fl_n; fl_done <= fl_n; end      // CRTC 0C, 0D
                    else if (s_reg & ~rh1) begin f_we <= 1; f_d <= regw(sreg, (sreg == 9'h060) ? 18'd1 : rfq); s_reg <= 0; sreg <= sreg + 1'b1; end
                    if ((start & ~op_wr) | busy | drain) begin scan <= 0; es <= E_GNT; end
                    else if (bk_v & ~bk_done & f_room) begin scan <= 1; si0 <= lo; si1 <= hi; sc <= lo; first <= 1; sum <= 0; es <= E_GNT; end
                end
                E_GNT: if (bgnt) begin if (busy) scan <= 0; es <= (qn != 0) ? E_SET : work; end       // the queue first. A scan steps back for a read
                E_PICK: begin                                // the next piece of what the 486 reads
                    if (ch4) begin now <= left; left <= 0; off <= abase; end
                    else if (oer) begin now <= hh ? left & 4'b1100 : left & 4'b0011; if (hh) left[3:2] <= 0; else left[1:0] <= 0; off <= abase | {14'd0, hh, 1'b0}; end
                    else begin now <= 4'd1 << ln; left[ln] <= 0; off <= abase | ln; end
                    es <= E_R0;
                end
                E_SET: es <= E_WE;
                E_WE: begin p_we <= 1; p_o <= wo; es <= (qn > 1) ? E_SET : work; end      // two clocks a word
                E_R0: es <= E_R1;                            // the address goes out
                E_R1: begin more <= at40 & ~more; if (~at40 | more) es <= E_R2; end      // the SRAM answers; it gets a clock more at 40 MHz
                E_R2: begin
                    lat <= b_q;
                    for (jr = 0; jr < 4; jr = jr + 1) if (now[jr])
                        op_q[8*jr +: 8] <= ch4 ? b_q[8*jr +: 8] : oer ? b_q[8*{gr[4][1], jr[0]} +: 8] : gr[5][3] ? cmp : b_q[8*gr[4][1:0] +: 8];
                    es <= (left == 0) ? E_REL : E_PICK;
                end
                // a block for the Pico: each address stands for two clocks on the pins (three at 40 MHz), S1 and the S0 that takes its word
                E_HEAD: begin if (si0 != si1) begin f_we <= 1; f_d <= {1'b1, head | {2'b00, fold(head) ^ 2'b01, 28'd0}}; end es <= E_S0; end
                E_S0: begin
                    if (~first) begin if (si0 != si1) begin f_we <= 1; f_d <= {1'b0, b_q}; end sum <= sum ^ b_q; end
                    first <= 0; es <= (first | ~last) ? E_S1 : (si0 != si1) ? E_SUM : E_ONE;
                end
                E_S1: begin more <= at40 & ~more; if (~at40 | more) begin last <= (sc == si1); sc <= sc + 1'b1; es <= E_S0; end end
                E_ONE: begin f_we <= 1; f_d <= {1'b1, head | {2'b00, fold(head) ^ fold(sum) ^ 2'b01, 28'd0}}; es <= E_SUM; end
                E_SUM: begin f_we <= 1; f_d <= {1'b0, sum}; es <= E_REL; bk_done <= 1; s_reg <= 1; end      // the one word, or the check
                E_REL: begin brel <= 1; es <= E_IDLE; if (~scan & busy) begin busy <= 0; op_done <= 1; end end
                default: es <= E_IDLE;
            endcase
        end

    // ---- words out: at most one every 360 ns, and a pause now and then so that the Pico can find the start of a word ----
    reg [4:0] pc5 = 0; reg tk = 0; always @(posedge clk50) if (pc5 == 17) begin pc5 <= 0; tk <= ~tk; end else pc5 <= pc5 + 1'b1;
    reg [2:0] ts; reg tok; reg [9:0] nw; reg [32:0] fo; reg fo_v, fo_r; reg w_v; reg [32:0] w;
    always @(posedge clk) begin if (f_we) fm[fw] <= f_d; fo <= fm[fr]; end
    always @(posedge clk)
        if (rst) begin ts <= 0; tok <= 0; nw <= 0; fr <= 0; fo_v <= 0; fo_r <= 0; w_v <= 0; w <= 0; tx_v <= 0; tx_d <= 0; end
        else begin
            ts <= {ts[1:0], tk}; if (ts[2] ^ ts[1]) tok <= 1;
            fo_r <= 0; fo_v <= fo_r;                         // the queue's memory answers a clock after fr moves
            if (~w_v & ~fo_r & ~fo_v & (fr != fw)) fo_r <= 1;
            if (fo_v) begin w <= fo; w_v <= 1; fr <= fr + 1'b1; end
            if (tx_ack) tx_v <= 0;
            if (tok & ~(ts[2] ^ ts[1])) begin
                tok <= 0;
                if (nw >= 1000) nw <= (nw == 1007) ? 10'd0 : nw + 1'b1;               // eight turns of silence, 2.9 us
                else if (w_v & ~tx_v) begin
                    if (w[32] & (nw >= 480)) nw <= 1000;     // only between packets
                    else begin nw <= nw + 1'b1; tx_v <= 1; tx_d <= w[31:0]; w_v <= 0; end
                end
            end
        end
endmodule

// Bridge FPGA side: a small queue and the three wires to the Pico. Two bits at every edge of the clock wire,
// changing together with it, highest first; a word is 16 edges, 320 ns, and leaves the clock low.
module vga_tx (input wire clk, rst, we, input wire [31:0] d, output reg v_clk, output reg [1:0] v_d);
    reg [31:0] m [0:15]; reg [3:0] wp, rp; reg [31:0] s; reg [4:0] n;
    initial begin v_clk = 0; v_d = 0; end
    always @(posedge clk) begin
        if (we) m[wp] <= d;
        if (rst) begin wp <= 0; rp <= 0; n <= 0; s <= 0; v_clk <= 0; v_d <= 0; end
        else begin
            if (we) wp <= wp + 1'b1;
            if (n != 0) begin n <= n - 1'b1; v_clk <= ~v_clk; v_d <= s[31:30]; s <= {s[29:0], 2'b00}; end
            else if (rp != wp) begin s <= m[rp]; rp <= rp + 1'b1; n <= 16; end
        end
    end
endmodule
`default_nettype wire
