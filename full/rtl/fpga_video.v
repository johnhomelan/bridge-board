// Video FPGA (MachXO2-4000): a VGA with its own SRAM, on the 486's local bus.
//
// The CPU FPGA says with v_sel, for one clock, that the cycle on the bus is for this chip. Port accesses and memory writes alike go into one long queue,
// so they keep their order and the 486 does not wait; only reads do. Everything behind the queue runs on clk50 with one SRAM access a clock.
//
// The picture goes to the Pico 2 as it would go to a monitor, a colour number a dot, over eight wires. p_clk turns over for each byte of the picture,
// p_ctl for each byte that says something about it. The dot clocks of a real VGA are not kept: a line always takes 31.8 us, but its dots, 8 or 9 to a
// character, are all there. A picture is w x h dots without a gap in the count, so that the Pico can let its DMA store them unwatched.
//
// VESA modes: the registers of Bochs' display interface at 1CE/1CF, which the LGPL VGA BIOS knows. In those the Pico asks for each line when its own
// output needs it (p_lreq turns over; twice within 100 ns for the first line), so it need not hold the whole picture. The BIOS is told of 896 KB of memory:
// that leaves out 800 x 600 in 65536 colours, whose dots would come too fast for the wires to the Pico.
//
// With bit 6 of the enable register all 1 MB is seen in one piece; the CPU FPGA puts it at E0000000.
//
// A read whose answer takes long must not keep DMA waiting: v_sel while it is under way says that the bus is wanted. The answer then waits, with v_ok high,
// until v_sel comes once more.
//
// Control bytes: A2 w h k    said between two pictures: w x 4 dots, h + 256 x k(1:0) lines; k bits 3-2: 0 colour numbers, 1 15-bit colour, 2 16-bit colour;
//                            bit 4: show nothing; bit 5: dots count twice across; bit 6: a VESA mode
//                A3 n r g b  colour n, 6 bits each. All colours are said again, one a line
`default_nettype none
module fpga_video #(parameter QB = 9) (                      // 2^QB: operations that may wait
    input  wire        clk50, cclk, hclk,                     // cclk: clk50 a quarter later. hclk: the 486's clock
    input  wire        v_sel, h_wr, h_mio, output wire v_ok,  // v_ok: room for a write; after a read it goes low until the data stand on the bus
    input  wire [19:2] la, input wire [3:0] lbe_n, inout wire [31:0] ld,
    output reg  [18:0] s_a, inout wire [15:0] s_d, output wire s_we_n, output reg s_oe_n, output reg [1:0] s_be_n,
    output reg  [7:0]  p_d, output reg p_ctl, output reg p_clk, input wire p_lreq
);
    wire mclk = clk50; reg [7:0] por = 0; always @(posedge mclk) if (~&por) por <= por + 1'b1; wire rst = ~&por;
    integer i;
    // ---- the 486's side: the bus is looked at in the middle of each clock, when nothing on it moves ----
    reg [19:2] la_n; reg [3:0] be_n; reg [31:0] ld_n; reg wr_n, mio_n; always @(negedge hclk) begin la_n <= la; be_n <= ~lbe_n; ld_n <= ld; wr_n <= h_wr; mio_n <= h_mio; end
    (* syn_ramstyle = "no_rw_check" *) reg [55:0] hm [0:(1<<QB)-1]; reg [QB:0] hw = 0, hg = 0, hr = 0, hrg = 0, hg1 = 0, hg2 = 0, rg1 = 0, rg2 = 0; wire [QB:0] hwn = hw + 1'b1, hrn = hr + 1'b1;
    function [QB:0] unG(input [QB:0] g); integer k; begin unG[QB] = g[QB]; for (k = QB - 1; k >= 0; k = k - 1) unG[k] = unG[k+1] ^ g[k]; end endfunction
    reg [QB:0] used = 0; reg room = 0, rdp = 0; reg [1:0] rt = 0; reg rtog; reg [31:0] rq, h_q; reg [2:0] dr_ = 0; reg drv = 0; reg rhold = 0;
    assign v_ok = room & ~rdp; assign ld = drv ? h_q : 32'bz;
    always @(posedge hclk) begin
        {rg2, rg1} <= {rg1, hrg}; used <= hw - unG(rg2); room <= (used < (1 << QB) - 8);
        rt <= {rt[0], rtog}; dr_ <= {dr_[1:0], 1'b0};
        if (v_sel) begin
            if (rdp | (dr_ != 0)) begin rhold <= 1; dr_ <= 0; end
            else if (rhold) begin rhold <= 0; dr_ <= 3'b111; end
            else begin hm[hw[QB-1:0]] <= {~mio_n, wr_n, la_n, be_n, ld_n}; hw <= hwn; hg <= hwn ^ (hwn >> 1); if (~wr_n) rdp <= 1; end
        end
        if (rdp & (rt[1] ^ rt[0])) begin rdp <= 0; h_q <= rq; if (~rhold & ~v_sel) dr_ <= 3'b111; end
    end
    always @(negedge hclk) drv <= dr_[2];                     // from half a clock after v_ok to half a clock after the 486 has taken them
    reg hv = 0; wire hpop; reg [55:0] ho; wire hne = (hrg != hg2), hld = hne & (~hv | hpop);
    always @(posedge mclk) begin {hg2, hg1} <= {hg1, hg}; if (hld) begin ho <= hm[hr[QB-1:0]]; hr <= hrn; hrg <= hrn ^ (hrn >> 1); end hv <= hld | (hv & ~hpop); end

    // ---- the operation at hand, ports a byte a clock ----
    reg [3:0] ol; reg ob; reg [31:0] od; reg [19:2] oa; reg ow, oi;
    wire [1:0] oln = ol[0] ? 2'd0 : ol[1] ? 2'd1 : ol[2] ? 2'd2 : 2'd3; wire [7:0] ody = od[8*oln +: 8]; wire [3:0] p = {oa[3:2], oln};
    wire s3c = (oa[9:4] == 6'h3C), s1c = (oa[9:4] == 6'h1C), s1d = (oa[9:4] == 6'h1D), scr = ~s3c & ~s1c & ~s1d; wire p_full; wire iow = ob & oi & ow & ~p_full, ior = ob & oi & ~ow;
    reg [7:0] cr [0:31]; reg [7:0] sr [0:7]; reg [7:0] gr [0:15]; reg [5:0] ar [0:31]; reg [7:0] misc, pmask, ar10; reg [2:0] si; reg [3:0] gi; reg [4:0] ci, ai; reg aff, pas; reg [7:0] dr, dw; reg [1:0] dc; reg dmode; reg [11:0] dacc;
    reg pl_we; reg [7:0] pl_n; reg [17:0] pl_d; reg [17:0] pq, pq2; (* ram_style = "block" *) reg [17:0] pal [0:255], pal2 [0:255]; reg [7:0] pr_n;
    always @(posedge mclk) begin pq <= pal[dr]; pq2 <= pal2[pr_n]; if (pl_we) begin pal[pl_n] <= pl_d; pal2[pl_n] <= pl_d; end end
    initial begin for (i = 0; i < 32; i = i + 1) begin cr[i] = 0; ar[i] = 0; end for (i = 0; i < 8; i = i + 1) sr[i] = 0; for (i = 0; i < 16; i = i + 1) gr[i] = 0; for (i = 0; i < 256; i = i + 1) begin pal[i] = 0; pal2[i] = 0; end end
    // Bochs' registers
    reg [3:0] xi; reg [2:0] x_id; reg [9:0] x_w, x_h; reg [4:0] x_bpp; reg x_en, x_caps, x_lfb; reg [3:0] x_bank; reg [10:0] x_vw; reg [10:0] x_ox; reg [10:0] x_oy; reg clr; reg [17:0] clra; reg x_chg;
    reg [15:0] xq; wire packed_ = x_en & (x_bpp > 4);         // memory as one run of bytes, seen through a 64 KB window
    always @* case (xi) 0: xq = {13'h1618, x_id}; 1: xq = x_caps ? 16'd800 : x_w; 2: xq = x_caps ? 16'd600 : x_h; 3: xq = x_caps ? 16'd16 : x_bpp; 4: xq = {9'd0, x_lfb, 4'd0, x_caps, x_en}; 5: xq = x_bank; 6: xq = x_vw; 7: xq = 16'd600; 8: xq = x_ox; 9: xq = x_oy; 10: xq = 16'd14; default: xq = 0; endcase
    reg vr, de; reg [7:0] ioq;
    always @* if (s1c) ioq = (oln == 3) ? xq[7:0] : (oln == 2) ? xi : 8'hFF; else if (s1d) ioq = (oln == 0) ? xq[15:8] : 8'hFF;
        else if (scr) ioq = (p == 10) ? {4'd0, vr, 2'b00, ~de} : (p[3:0] == 5) ? cr[ci] : (p[3:0] == 4) ? {3'd0, ci} : 8'hFF;
        else case (p) 0: ioq = {2'd0, pas, ai}; 1: ioq = (ai == 16) ? ar10 : {2'd0, ar[ai]}; 2: ioq = 8'h10; 4: ioq = {5'd0, si}; 5: ioq = sr[si]; 6: ioq = pmask; 7: ioq = {6'd0, {2{dmode}}}; 8: ioq = dw;
            9: ioq = {2'd0, (dc == 0) ? pq[17:12] : (dc == 1) ? pq[11:6] : pq[5:0]}; 12: ioq = misc; 14: ioq = {4'd0, gi}; 15: ioq = gr[gi]; default: ioq = 8'hFF; endcase
    wire xword = (ol[3:2] == 2'b11) | xw2; reg xw2;           // a word at 1CE is the index; a byte at 1CF the low half of the data, whose high half is at 1D0
    always @(posedge mclk) begin
        pl_we <= 0; x_chg <= 0; xw2 <= 0;
        if (rst) begin misc <= 0; pmask <= 8'hFF; aff <= 0; pas <= 0; dc <= 0; dmode <= 0; si <= 0; gi <= 0; ci <= 0; ai <= 0; dr <= 0; dw <= 0; dacc <= 0; pl_n <= 0; pl_d <= 0; ar10 <= 0;
            xi <= 0; x_id <= 0; x_w <= 640; x_h <= 480; x_bpp <= 8; x_en <= 0; x_caps <= 0; x_lfb <= 0; x_bank <= 0; x_vw <= 640; x_ox <= 0; x_oy <= 0; end
        else if (iow & s3c) case (p)
            0: begin aff <= ~aff; if (~aff) begin ai <= ody[4:0]; pas <= ody[5]; end else if (ai == 16) ar10 <= ody; else ar[ai] <= ody[5:0]; end
            2: misc <= ody; 4: si <= ody[2:0]; 5: sr[si] <= ody; 6: pmask <= ody; 7: begin dr <= ody; dc <= 0; dmode <= 1; end 8: begin dw <= ody; dc <= 0; dmode <= 0; end
            9: if (dc == 2) begin dc <= 0; dw <= dw + 1'b1; pl_we <= 1; pl_n <= dw; pl_d <= {dacc, ody[5:0]}; end else begin dc <= dc + 1'b1; dacc <= {dacc[5:0], ody[5:0]}; end
            14: gi <= ody[3:0]; 15: gr[gi] <= ody; default: ; endcase
        else if (iow & s1c) begin
            if (oln == 2) begin xi <= ody[3:0]; xw2 <= ol[3]; end
            else if (oln == 3 & ~xw2) begin x_chg <= 1; case (xi)
                0: x_id <= ody[2:0]; 1: x_w[7:0] <= ody; 2: x_h[7:0] <= ody; 3: x_bpp <= ody[4:0]; 5: x_bank <= ody[3:0]; 6: x_vw[7:0] <= ody; 8: x_ox[7:0] <= ody; 9: x_oy[7:0] <= ody;
                4: begin x_en <= ody[0]; x_caps <= ody[1]; x_lfb <= ody[6]; if (ody[0] & ~x_en) begin x_vw <= {1'b0, x_w}; x_ox <= 0; x_oy <= 0; x_bank <= 0; end end default: ; endcase end end
        else if (iow & s1d) begin if (oln == 0) begin x_chg <= 1; case (xi) 1: x_w[9:8] <= ody[1:0]; 2: x_h[9:8] <= ody[1:0]; 6: x_vw[10:8] <= ody[2:0]; 8: x_ox[10:8] <= ody[2:0]; 9: x_oy[10:8] <= ody[2:0]; default: ; endcase end end
        else if (iow & scr) begin if (p == 4) ci <= ody[4:0]; else if (p == 5) begin if (~cr[17][7] | ci > 7) cr[ci] <= ody; else if (ci == 7) cr[7][4] <= ody[4]; end end
        else if (ior & scr & (p == 10)) aff <= 0;
        else if (ior & s3c & (p == 9)) begin if (dc == 2) begin dc <= 0; dr <= dr + 1'b1; end else dc <= dc + 1'b1; end
    end
    wire clr_go = iow & s1c & (oln == 3) & ~xw2 & (xi == 4) & ody[0] & ~x_en & ~ody[7];           // switching a VESA mode on clears the memory

    // ---- memory operations, split as a VGA would ----
    wire ch4 = sr[4][3] | packed_, oew = ~sr[4][2], oer = gr[5][4]; wire [1:0] win = gr[6][3:2]; wire ohh = (ol[1:0] == 0);
    wire [17:0] obase = packed_ ? {x_lfb ? oa[19:16] : x_bank, oa[15:2]} : {2'b00, oa[15] & ~win[1], oa[14:2], 2'b00};
    wire memw = ob & ~oi & ow, memr = ob & ~oi & ~ow;
    wire [3:0] orest = oi ? ol & ~(4'd1 << oln) : ch4 ? 4'd0 : (ow ? oew : oer) ? (ohh ? 4'd0 : ol & 4'b1100) : ol & ~(4'd1 << oln);
    reg p1_v; reg [17:0] p1_o; reg [3:0] wbe; reg [31:0] host, lat; reg p2_v; reg [17:0] p2_o; reg [3:0] p2_be; reg [31:0] p2_d, alu; reg p1_raw;
    reg [53:0] wm [0:15]; reg [4:0] wwp, wrp; wire [4:0] wn = wwp - wrp; wire [53:0] we_ = wm[wrp[3:0]]; reg w_room; always @(posedge mclk) w_room <= (wn < 11);
    wire rd_last; wire step = oi ? ~ow | ~p_full : ~clr & (ow ? w_room : rd_last);     // while memory is being cleared (10 ms) registers go on
    assign hpop = hv & (~ob | (step & (orest == 0)));
    always @(posedge mclk)
        if (rst) begin ob <= 0; ol <= 0; od <= 0; oa <= 0; ow <= 0; oi <= 0; p1_v <= 0; p2_v <= 0; wwp <= 0; clr <= 0; clra <= 0; p1_raw <= 0; end
        else begin
            if (hpop) begin ob <= 1; {oi, ow, oa, ol, od} <= ho; end else if (ob & step) begin ol <= orest; if (orest == 0) ob <= 0; end
            if (clr_go) begin clr <= 1; clra <= 0; end else if (clr & w_room) begin clra <= clra + 1'b1; if (&clra) clr <= 0; end
            p1_v <= (memw | clr) & w_room; p1_raw <= ch4 | clr;
            if (clr) begin p1_o <= clra; host <= 0; wbe <= 4'hF; end
            else if (ch4) begin p1_o <= obase; host <= od; wbe <= ol & (packed_ ? 4'hF : sr[2][3:0]); end
            else if (oew) begin p1_o <= obase | {ohh, 1'b0}; host <= {2{ohh ? od[31:16] : od[15:0]}}; wbe <= sr[2][3:0] & {2{ohh ? ol[3:2] : ol[1:0]}}; end
            else begin p1_o <= obase | oln; host <= {4{ody}}; wbe <= sr[2][3:0]; end
            p2_v <= p1_v & (wbe != 0); p2_o <= p1_o; p2_be <= wbe; p2_d <= alu; if (p2_v) begin wm[wwp[3:0]] <= {p2_o, p2_be, p2_d}; wwp <= wwp + 1'b1; end
        end
    function [7:0] rot(input [7:0] x, input [2:0] n); rot = {x, x} >> n; endfunction
    function [7:0] fun(input [1:0] f, input [7:0] x, input [7:0] l); fun = (f == 0) ? x : (f == 1) ? (x & l) : (f == 2) ? (x | l) : (x ^ l); endfunction
    reg [7:0] hb, hr_, m; integer j, jr;
    always @* begin alu = 0; m = 0; hb = 0; hr_ = 0;
        for (j = 0; j < 4; j = j + 1) begin hb = host[8*j +: 8]; hr_ = rot(hb, gr[3][2:0]); m = gr[8];
            case (gr[5][1:0]) 0: hb = gr[1][j] ? {8{gr[0][j]}} : hr_; 1: hb = 0; 2: hb = {8{hb[j]}}; 3: begin m = hr_ & gr[8]; hb = {8{gr[0][j]}}; end endcase
            alu[8*j +: 8] = (gr[5][1:0] == 1) ? lat[8*j +: 8] : (fun(gr[3][4:3], hb, lat[8*j +: 8]) & m) | (lat[8*j +: 8] & ~m); end
        if (p1_raw) alu = host; end                           // the 256-colour modes bypass all that

    // ---- the SRAM: the screen first, then what the 486 reads, then its writes. Planes 0-1 are the first word of a pair, 2-3 the second ----
    reg [2:0] own1, own2; reg [15:0] lo, sdr, s_do; reg s_doe, s_we; localparam N = 0, WR = 1, RDL = 2, RDH = 3, SL = 4, SH = 5, VB = 6;
    always @(posedge cclk) sdr <= s_d;                       // the SRAM's answer, a quarter clock late
    assign s_d = s_doe ? s_do : 16'bz; assign s_we_n = ~(s_we & cclk);         // WE# is low for the middle half of the clock
    reg wh, rh, sh; wire scr_req, vb_req; wire [15:0] scr_o; wire [1:0] scr_need; wire scr_ack; reg [18:0] vb_a; wire r_now, r_go_; reg r_go; wire [17:0] r_off = ch4 ? obase : oer ? obase | {ohh, 1'b0} : obase | oln;
    wire do_s = scr_req | vb_req, do_r = ~do_s & (r_go | r_now), do_w = ~do_s & ~do_r & (wn != 0);
    wire wskip = ~wh & (we_[33:32] == 0), whh = wh | wskip, wlast = wh | (we_[35:34] == 0) | wskip;
    wire sh_now = (scr_need == 2'b10) | sh; assign scr_ack = scr_req & (sh_now | (scr_need == 2'b01));
    always @(posedge mclk)
        if (rst) begin s_a <= 0; s_do <= 0; s_doe <= 0; s_we <= 0; s_oe_n <= 1; s_be_n <= 3; own1 <= 0; own2 <= 0; wrp <= 0; wh <= 0; rh <= 0; sh <= 0; end
        else begin
            s_we <= 0; s_doe <= 0; s_oe_n <= 1; own1 <= N; own2 <= own1;
            if (scr_req) begin s_a <= {2'b00, scr_o, sh_now}; s_oe_n <= 0; s_be_n <= 0; own1 <= sh_now ? SH : SL; sh <= ~scr_ack; end
            else if (vb_req) begin s_a <= vb_a; s_oe_n <= 0; s_be_n <= 0; own1 <= VB; end
            else if (do_r) begin s_a <= {r_off, rh}; s_oe_n <= 0; s_be_n <= 0; own1 <= rh ? RDH : RDL; rh <= ~rh; end
            else if (do_w) begin s_a <= {we_[53:36], whh}; s_do <= whh ? we_[31:16] : we_[15:0]; s_be_n <= ~(whh ? we_[35:34] : we_[33:32]); s_we <= 1; s_doe <= 1; own1 <= WR;
                if (wlast) begin wh <= 0; wrp <= wrp + 1'b1; end else wh <= 1; end
        end
    // what the 486 reads: after every write before it. In the 256-colour modes it gets the whole word, whatever it asked for: the CPU FPGA keeps that
    reg rs; assign r_now = memr & ~clr & (wn == 0) & ~p1_v & ~p2_v & ~rs; assign rd_last = (own2 == RDH); wire [31:0] rl = {sdr, lo}; reg [7:0] cmp; integer jc;
    always @* begin cmp = 8'hFF; for (jc = 0; jc < 4; jc = jc + 1) if (gr[7][jc]) cmp = cmp & ~(rl[8*jc +: 8] ^ {8{gr[2][jc]}}); end
    always @(posedge mclk)
        if (rst) begin rs <= 0; r_go <= 0; lat <= 0; lo <= 0; rq <= 0; rtog <= 0; end
        else begin
            if (own2 == RDL) lo <= sdr; if (rd_last) begin lat <= rl; rs <= 0; end
            if (r_now) begin rs <= 1; r_go <= 1; end if (do_r & rh) r_go <= 0;
            if (rd_last) for (jr = 0; jr < 4; jr = jr + 1) if (ch4 | (oer ? (jr[1] == ohh) : (jr == oln))) rq[8*jr +: 8] <= ch4 ? rl[8*jr +: 8] : oer ? rl[8*{gr[4][1], jr[0]} +: 8] : gr[5][3] ? cmp : rl[8*gr[4][1:0] +: 8];
            if (ior) rq[8*oln +: 8] <= ioq;
            if (ob & ~ow & step & (orest == 0)) rtog <= ~rtog;
        end

    // ---- the VGA's beam: 1589 clocks a line, as many lines as the CRTC asks for ----
    reg [10:0] hc; reg [9:0] vc, vt, vs, vd; wire [9:0] vt_c = {cr[7][5], cr[7][0], cr[6]}, lc = {cr[9][6], cr[7][4], cr[24]}; wire hend = (hc == 1588), vend = (vc >= vt);
    reg [15:0] line, addr; reg [4:0] row; reg dbl; reg [5:0] frames; reg [2:0] panr; reg split;
    always @(posedge mclk) begin
        if (rst) begin hc <= 0; vc <= 0; vt <= 449; vs <= 412; vd <= 399; vr <= 0; de <= 0; line <= 0; row <= 0; dbl <= 0; frames <= 0; split <= 0; end
        else begin
            hc <= hend ? 11'd0 : hc + 1'b1; vr <= (vc >= vs) & (vc < vs + 2); de <= (vc <= vd) & (hc < 1271);
            if (vt_c > 300) begin vt <= vt_c + 1'b1; vs <= {cr[7][7], cr[7][2], cr[16]}; vd <= {cr[7][6], cr[7][1], cr[18]}; end else begin vt <= 448; vs <= 412; vd <= 399; end
            if (hend) begin
                if (vend) begin vc <= 0; row <= cr[8][4:0]; line <= {cr[12], cr[13]} + cr[8][6:5]; frames <= frames + 1'b1; dbl <= 0; split <= 0; end
                else begin vc <= vc + 1'b1; dbl <= cr[9][7] & ~dbl;
                    if (vc == lc) begin line <= 0; row <= 0; dbl <= 0; split <= 1; end
                    else if (~cr[9][7] | dbl) begin if (row == cr[9][4:0]) begin row <= 0; line <= line + {cr[19], 1'b0}; end else row <= row + 1'b1; end end
            end
        end
    end
    // characters, or groups of eight dots: fetched in one slot of 16 clocks (32 if dots count twice), shown in the next. One more than the line has, for sideways scrolling
    wire txt = ~gr[6][0], c256 = gr[5][6], half = sr[1][3]; reg run; reg dark, dark_f, fhead; reg [5:0] ph; wire d9 = txt & ~sr[1][0]; wire slot_end = (ph == (half ? (d9 ? 6'd35 : 6'd31) : d9 ? 6'd17 : 6'd15)); wire vis = (vc <= vd) & ~x_en; reg [1:0] act;
    wire [15:0] ma = cr[20][6] ? {addr[13:0], 2'b00} : cr[23][6] ? addr : {addr[14:0], cr[23][5] ? addr[15] : addr[13]}; wire [15:0] mb = {ma[15], cr[23][1] ? ma[14] : row[1], cr[23][0] ? ma[13] : row[0], ma[12:0]};
    reg [1:0] fs; reg [15:0] ca; reg [31:0] fw_; reg [7:0] font; reg [31:0] shr; reg [7:0] natt; reg ncur, cur_f; wire [2:0] fmap = ca[11] ? {sr[3][5], sr[3][3:2]} : {sr[3][4], sr[3][1:0]};
    assign scr_req = (fs == 1) | (fs == 3); assign scr_o = (fs == 3) ? {fmap[1:0], fmap[2], ca[7:0], row} : mb; assign scr_need = (fs == 3) ? 2'b10 : txt ? 2'b01 : 2'b11;
    function [31:0] cga(input [31:0] x); integer b; for (b = 0; b < 4; b = b + 1) begin cga[7-b] = x[6-2*b]; cga[15-b] = x[7-2*b]; cga[3-b] = x[14-2*b]; cga[11-b] = x[15-2*b]; cga[23-b] = x[22-2*b]; cga[31-b] = x[23-2*b]; cga[19-b] = x[30-2*b]; cga[27-b] = x[31-2*b]; end endfunction
    wire [3:0] pan0 = (split & ar10[5]) ? 4'd0 : ar[19][3:0]; wire [3:0] pan = c256 ? {2'b00, pan0[2:1]} : d9 ? (pan0[3] ? 4'd0 : pan0 + 1'b1) : {1'b0, pan0[2:0]};
    reg [9:0] left_; reg [3:0] skip; reg s9; reg dv; reg [7:0] dx; wire ptick = c256 ? (half ? (ph[2:0] == 7) : (ph[1:0] == 3)) : half ? (ph[1:0] == 3) : ph[0]; wire [7:0] cols = cr[1] + 8'd1; wire [9:0] vis_w = c256 ? {cols, 2'b00} : {cols, 3'b000} + (d9 ? cols : 8'd0);
    reg [3:0] c; reg on; always @* begin c = {shr[31], shr[23], shr[15], shr[7]}; on = (shr[7] | ncur) & ~(ar10[3] & natt[7] & frames[5] & ~ncur);
        if (txt) c = on ? natt[3:0] : {natt[7] & ~ar10[3], natt[6:4]}; end
    wire [3:0] cm = c & ar[18][3:0];
    always @(posedge mclk)
        if (rst) begin run <= 0; ph <= 0; s9 <= 0; fs <= 0; ca <= 0; fw_ <= 0; font <= 0; shr <= 0; natt <= 0; ncur <= 0; cur_f <= 0; act <= 0; left_ <= 0; skip <= 0; dv <= 0; dx <= 0; addr <= 0; dark <= 1; dark_f <= 1; fhead <= 0; end
        else begin
            dv <= 0; dark <= ~pas | sr[1][5]; fhead <= hend & (x_en ? vend : (vc == vd)); if (fhead) dark_f <= dark;
            if (own2 == SL) begin fw_[15:0] <= sdr; ca <= sdr; end if (own2 == SH) begin if (txt) font <= sdr[7:0]; else fw_[31:16] <= sdr; end
            case (fs) 1: if (scr_ack) fs <= txt ? 2 : 0; 2: if (own2 == SL) fs <= 3; 3: if (scr_ack) fs <= 0; default: ; endcase
            if (hc == 8) begin addr <= line; ph <= 0; act <= 0; left_ <= vis_w; skip <= pan; run <= vis; if (vis) fs <= 1; end
            else if (run) begin
                ph <= slot_end ? 6'd0 : ph + 1'b1;
                if (act[0] & ptick) begin
                    if (skip != 0) skip <= skip - 1'b1; else if (left_ != 0) begin left_ <= left_ - 1'b1; dv <= 1; if (left_ == 1) run <= 0; end
                    dx <= pmask & (c256 ? shr[7:0] : {ar[20][3:2], ar10[7] ? ar[20][1:0] : ar[cm][5:4], ar[cm][3:0]});
                    shr <= c256 ? shr >> 8 : {shr[30:24], 1'b0, shr[22:16], 1'b0, shr[14:8], 1'b0, shr[6:0], s9};
                end
                if (ph == 2) cur_f <= (addr == {cr[14], cr[15]}) & (row >= cr[10][4:0]) & (row <= cr[11][4:0]) & ~cr[10][5] & frames[4];
                if (slot_end) begin
                    act <= {act[0], 1'b1}; addr <= addr + 1'b1; fs <= 1;
                    shr <= txt ? {24'd0, (row == cr[20][4:0] & ca[10:8] == 1 & ca[14:12] == 0) ? 8'hFF : font} : gr[5][5] ? cga(fw_) : fw_; s9 <= txt & font[0] & ar10[2] & (ca[7:5] == 3'b110); natt <= ca[15:8]; ncur <= cur_f & txt;
                end
            end
        end

    // ---- VESA modes: a line whenever the Pico asks ----
    reg [2:0] lq; reg [3:0] lw; reg l1st; wire lgo = (lw == 1); reg [19:0] ltop, lat_; reg [11:0] pitch; reg [10:0] vleft, vneed; reg [15:0] bf [0:7]; reg [3:0] bw, br, bres; wire [3:0] bn = bw - br, bcom = bres - br; reg bhalf; reg vline, vodd;
    wire [1:0] fmt = (x_bpp <= 8) ? 2'd0 : (x_bpp == 15) ? 2'd1 : 2'd2; reg [4:0] mk; reg [19:0] macc, mshl; reg [10:0] mm; reg [19:0] top;     // first byte of the picture: y offset x pitch + x offset
    wire b2 = (x_bpp > 8), pl4 = (x_bpp == 4); assign vb_req = vline & (vneed != 0) & (bcom < 7) & ~scr_req;
    wire [11:0] line_b = b2 ? {1'b0, x_w, 1'b0} : pl4 ? {3'b0, x_w[9:1]} : {2'b0, x_w};
    reg vv; reg [7:0] vx; reg [31:0] psh; reg [3:0] pk; wire [15:0] bq = bf[br[2:0]]; wire [3:0] pcx = {psh[31], psh[23], psh[15], psh[7]} & ar[18][3:0];
    always @(posedge mclk) begin
        lq <= {lq[1:0], p_lreq}; vv <= 0; if (lw != 0) lw <= lw - 1'b1; if (lq[2] ^ lq[1]) begin if (lw == 0) begin lw <= 9; l1st <= 0; end else l1st <= 1; end
        if (rst) begin lq <= 0; lw <= 0; l1st <= 0; vline <= 0; vneed <= 0; vleft <= 0; bw <= 0; br <= 0; bres <= 0; bhalf <= 0; vb_a <= 0; ltop <= 0; mk <= 0; top <= 0; pitch <= 640; macc <= 0; mshl <= 0; mm <= 0; pk <= 0; psh <= 0; vodd <= 0; end
        else begin
            pitch <= b2 ? {x_vw, 1'b0} : pl4 ? {2'b00, x_vw[10:1]} : {1'b0, x_vw};
            if (x_chg) begin mk <= 13; end
            else if (mk == 13) begin mk <= 12; macc <= b2 ? {x_ox, 1'b0} : pl4 ? {x_ox[10:3], 2'b00} : x_ox; mshl <= pitch; mm <= x_oy; end
            else if (mk > 1) begin mk <= mk - 1'b1; if (mm[0]) macc <= macc + mshl; mshl <= mshl << 1; mm <= mm >> 1; end
            else if (mk == 1) begin mk <= 0; top <= macc; end
            if (lgo & x_en) begin
                vline <= 1; bw <= 0; br <= 0; bres <= 0; pk <= 0;
                ltop <= l1st ? top + pitch : ltop + pitch; vb_a <= l1st ? top[19:1] : ltop[19:1]; bhalf <= l1st ? top[0] : ltop[0];
                vneed <= line_b[11:1] + (l1st ? top[0] : ltop[0]); vleft <= pl4 ? {1'b0, x_w} : line_b[10:0];
            end else begin
                if (vb_req) begin vb_a <= vb_a + 1'b1; vneed <= vneed - 1'b1; bres <= bres + 1'b1; end
                if (own2 == VB) begin bf[bw[2:0]] <= sdr; bw <= bw + 1'b1; end
                if (vleft != 0) begin
                    if (pl4) begin if (pk[2:0] == 0 & ~pk[3]) begin if (bn >= 2) begin psh <= {bf[br[2:0] + 3'd1], bq}; br <= br + 2'd2; pk <= 8; end end
                        else begin vv <= 1; vx <= pmask & {ar[20][3:2], ar10[7] ? ar[20][1:0] : ar[pcx][5:4], ar[pcx][3:0]}; psh <= {psh[30:24], 1'b0, psh[22:16], 1'b0, psh[14:8], 1'b0, psh[6:0], 1'b0}; pk <= pk - 1'b1; vleft <= vleft - 1'b1; end end
                    else if (bn != 0) begin vv <= 1; vx <= bhalf ? bq[15:8] : bq[7:0]; bhalf <= ~bhalf; if (bhalf) br <= br + 1'b1; vleft <= vleft - 1'b1; end
                end
                if (vleft == 0 & vneed == 0 & bcom == 0) vline <= 0;
            end
        end
    end

    // ---- to the Pico: dots when there are any, control bytes in between ----
    reg [25:0] pf [0:15]; reg [4:0] pw, pr; wire [4:0] pn = pw - pr; assign p_full = (pn >= 14) & s3c; reg [25:0] pe; reg [2:0] pk_, hk; reg again, pnew;
    wire [7:0] h0 = x_en ? x_w[9:2] : vis_w[9:2]; wire [9:0] h1 = x_en ? x_h : vd + 1'b1;
    always @(posedge mclk) begin
        if (pl_we) pf[pw[3:0]] <= {pl_n, pl_d}; pe <= pf[pr[3:0]];
        if (rst) begin pw <= 0; pr <= 0; pk_ <= 0; hk <= 0; p_clk <= 0; p_ctl <= 0; p_d <= 0; pr_n <= 0; again <= 0; pnew <= 0; end
        else begin
            if (pl_we) pw <= pw + 1'b1; if (hend) again <= 1; if (fhead) hk <= 4;
            if (dv | vv) begin p_d <= dv ? dx : vx; p_clk <= ~p_clk; end
            else if (pk_ != 0) begin
                p_ctl <= ~p_ctl; pk_ <= pk_ - 1'b1;
                case (pk_) 4: p_d <= pnew ? pe[25:18] : pr_n; 3: p_d <= pnew ? pe[17:12] : pq2[17:12]; 2: p_d <= pnew ? pe[11:6] : pq2[11:6];
                    default: begin p_d <= pnew ? pe[5:0] : pq2[5:0]; if (pnew) pr <= pr + 1'b1; else pr_n <= pr_n + 1'b1; end endcase
            end
            else if (hk != 0) begin p_ctl <= ~p_ctl; hk <= hk - 1'b1; case (hk) 4: p_d <= 8'hA2; 3: p_d <= h0; 2: p_d <= h1[7:0]; default: p_d <= {1'b0, x_en, ~x_en & (c256 | half), dark_f & ~x_en, x_en ? fmt : 2'b00, h1[9:8]}; endcase end
            else if ((pn != 0 | again) & ~pl_we) begin p_ctl <= ~p_ctl; p_d <= 8'hA3; pk_ <= 4; pnew <= (pn != 0); if (pn == 0) again <= 0; end      // one colour a line again, when no new ones wait
        end
    end
endmodule
`default_nettype wire
