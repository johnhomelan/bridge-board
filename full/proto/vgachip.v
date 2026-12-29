// Prototype: a VGA in its own chip (MachXO2-4000, TQFP-144) on the 486's local bus, with its own 256K x 16 SRAM.
// Host side on hclk (the 486's bus clock); everything else on mclk (50 MHz), one SRAM access a clock.
// All that the 486 does here, port and memory writes alike, goes through one queue, so it keeps its order by itself.
`default_nettype none
module vgachip #(parameter QB = 9) (                         // 2^QB: how many operations of the 486 can wait
    input  wire        hclk, mclk, cclk, rst,                  // cclk: mclk a quarter later, takes in what the SRAM says
    input  wire        h_sel, h_io, h_wr,                      // from the CPU FPGA: this cycle is for video, one clock; address and data stand
    input  wire [16:0] h_a, input wire [3:0] h_be, input wire [31:0] h_d, output reg [31:0] h_q,
    output wire        h_room, output reg h_done,              // room for a write; read data stand
    output reg  [17:0] s_a, output reg [15:0] s_do, input wire [15:0] s_di, output reg s_doe, output reg s_we, s_oe, output reg [1:0] s_be,
    output reg  [7:0]  px, output reg px_v, output reg px_de, px_hs, px_vs,             // colour numbers in screen order
    output reg         pl_we, output reg [7:0] pl_n, output reg [17:0] pl_d             // palette changes, sent in the same stream
);
    // ---- queue from the 486 ----
    (* syn_ramstyle = "no_rw_check" *) reg [53:0] hm [0:(1<<QB)-1]; reg [QB:0] hw = 0, hg = 0, hr = 0, hrg = 0, hg1 = 0, hg2 = 0, rg1 = 0, rg2 = 0; wire [QB:0] hwn = hw + 1'b1, hrn = hr + 1'b1;
    function [QB:0] unG(input [QB:0] g); integer k; begin unG[QB] = g[QB]; for (k = QB - 1; k >= 0; k = k - 1) unG[k] = unG[k+1] ^ g[k]; end endfunction
    reg [QB:0] used = 0; assign h_room = (used < (1 << QB) - 4);
    always @(posedge hclk) begin {rg2, rg1} <= {rg1, hrg}; used <= hw - unG(rg2); if (h_sel) begin hm[hw[QB-1:0]] <= {h_io, h_wr, h_a[16:2], h_be, h_d, 1'b0}; hw <= hwn; hg <= hwn ^ (hwn >> 1); end end
    reg hv = 0; wire hpop; reg [53:0] ho; wire hne = (hrg != hg2), hld = hne & (~hv | hpop);                 // block RAM, its output register holds the next one
    always @(posedge mclk) begin {hg2, hg1} <= {hg1, hg}; if (hld) begin ho <= hm[hr[QB-1:0]]; hr <= hrn; hrg <= hrn ^ (hrn >> 1); end hv <= hld | (hv & ~hpop); end
    wire o_io = ho[53], o_wr = ho[52]; wire [16:2] o_a = ho[51:37]; wire [3:0] o_be = ho[36:33]; wire [31:0] o_d = ho[32:1];
    // ---- registers, a byte a clock ----
    reg [7:0] cr [0:31]; reg [7:0] sr [0:7]; reg [7:0] gr [0:15]; reg [5:0] ar [0:31]; reg [7:0] misc, pmask; reg [2:0] si; reg [3:0] gi; reg [4:0] ci, ai; reg aff, pas; reg [7:0] dr, dw; reg [1:0] dc; reg [11:0] dacc;
    reg [3:0] ol; reg ob; reg [31:0] od; reg [16:2] oa; reg ow, oi;             // the operation being done, and its bytes still to do
    wire [1:0] oln = ol[0] ? 2'd0 : ol[1] ? 2'd1 : ol[2] ? 2'd2 : 2'd3; wire [7:0] ody = od[8*oln +: 8]; wire [3:0] p = {oa[3:2], oln}; wire s3c = (oa[9:4] == 6'h3C); wire iow = ob & oi & ow, ior = ob & oi & ~ow;
    initial begin for (i = 0; i < 32; i = i + 1) begin cr[i] = 0; ar[i] = 0; end for (i = 0; i < 8; i = i + 1) sr[i] = 0; for (i = 0; i < 16; i = i + 1) gr[i] = 0; end
    integer i; reg [7:0] ioq; reg [17:0] pq; (* ram_style = "block" *) reg [17:0] pal [0:255]; always @(posedge mclk) begin pq <= pal[dr]; if (pl_we) pal[pl_n] <= pl_d; end
    wire vbl_s, dis_s;
    always @* if (s3c) case (p) 0: ioq = {2'd0, pas, ai}; 1: ioq = {2'd0, ar[ai]}; 4: ioq = si; 5: ioq = sr[si]; 6: ioq = pmask; 8: ioq = dw; 9: ioq = {2'd0, (dc == 0) ? pq[17:12] : (dc == 1) ? pq[11:6] : pq[5:0]}; 12: ioq = misc; 14: ioq = gi; 15: ioq = gr[gi]; default: ioq = 8'hFF; endcase
        else ioq = p[3] ? {4'd0, vbl_s, 2'b00, ~dis_s} : p[0] ? cr[ci] : ci;
    always @(posedge mclk) begin
        pl_we <= 0;
        if (rst) begin misc <= 0; pmask <= 8'hFF; aff <= 0; pas <= 0; dc <= 0; si <= 0; gi <= 0; ci <= 0; ai <= 0; dr <= 0; dw <= 0; dacc <= 0; pl_n <= 0; pl_d <= 0; end
        else if (iow & s3c) case (p)
            0: begin aff <= ~aff; if (~aff) begin ai <= ody[4:0]; pas <= ody[5]; end else ar[ai] <= ody[5:0]; end
            2: misc <= ody; 4: si <= ody[2:0]; 5: sr[si] <= ody; 6: pmask <= ody; 7: begin dr <= ody; dc <= 0; end 8: begin dw <= ody; dc <= 0; end
            9: if (dc == 2) begin dc <= 0; dw <= dw + 1'b1; pl_we <= 1; pl_n <= dw; pl_d <= {dacc, ody[5:0]}; end else begin dc <= dc + 1'b1; dacc <= {dacc[5:0], ody[5:0]}; end
            14: gi <= ody[3:0]; 15: gr[gi] <= ody; default: ; endcase
        else if (iow & ~p[3]) begin if (~p[0]) ci <= ody[4:0]; else if (~cr[17][7] | ci > 7) cr[ci] <= ody; else if (ci == 7) cr[7][4] <= ody[4]; end
        else if (ior & ~s3c & p[3]) aff <= 0;
        else if (ior & s3c & p == 9) begin if (dc == 2) begin dc <= 0; dr <= dr + 1'b1; end else dc <= dc + 1'b1; end
    end
    // ---- memory operations, split as the VGA would ----
    wire ch4 = sr[4][3], oew = ~sr[4][2], oer = gr[5][4]; wire [1:0] win = gr[6][3:2]; wire ohh = (ol[1:0] == 0);
    wire [15:0] obase = {(win == 0) ? oa[16] : 1'b0, 1'b0, 14'd0} | {(win[1] ? 1'b0 : oa[15]), oa[14:2], 2'b00};
    wire memw = ob & ~oi & ow, memr = ob & ~oi & ~ow;
    wire [3:0] orest = oi ? ol & ~(4'd1 << oln) : ch4 ? 4'd0 : (ow ? oew : oer) ? (ohh ? 4'd0 : ol & 4'b1100) : ol & ~(4'd1 << oln);
    reg p1_v; reg [15:0] p1_o; reg [3:0] wbe; reg [31:0] host, lat; reg p2_v; reg [15:0] p2_o; reg [3:0] p2_be; reg [31:0] p2_d, alu;
    reg [51:0] wm [0:15]; reg [4:0] wwp, wrp; wire [4:0] wn = wwp - wrp; wire [51:0] we_ = wm[wrp[3:0]]; wire w_room = (wn < 13);
    reg rdq, rdw; reg [3:0] rnow; wire rd_last;
    wire step = memw ? w_room : memr ? rd_last : 1'b1;
    assign hpop = hv & (~ob | (step & (orest == 0)));
    always @(posedge mclk)
        if (rst) begin ob <= 0; ol <= 0; od <= 0; oa <= 0; ow <= 0; oi <= 0; p1_v <= 0; p2_v <= 0; wwp <= 0; end
        else begin
            if (hpop) begin ob <= 1; oi <= o_io; ow <= o_wr; oa <= o_a; ol <= o_be; od <= o_d; end else if (ob & step) begin ol <= orest; if (orest == 0) ob <= 0; end
            p1_v <= memw & w_room;
            if (ch4) begin p1_o <= obase; host <= od; wbe <= ol & sr[2][3:0]; end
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
        if (ch4) alu = host; end
    // ---- the SRAM: the screen first, then what the 486 reads, then its writes. A plane word is two accesses, planes 0-1 and 2-3 ----
    reg [15:0] sdr; always @(posedge cclk) sdr <= s_di;      // input registers in the pads
    reg [2:0] own1, own2; reg [15:0] lo; reg [1:0] half1; localparam N = 0, WR = 1, RDL = 2, RDH = 3, SL = 4, SH = 5;
    reg wh; reg rh, rbusy; wire scr_req; wire [15:0] scr_o; wire [1:0] scr_need; reg sh; wire scr_ack; reg [15:0] r_off; reg r_go; wire r_now; wire [15:0] r_offn;
    wire do_s = scr_req, do_r = ~do_s & (r_go | r_now), do_w = ~do_s & ~do_r & (wn != 0);
    wire [1:0] wbh = wh ? we_[35:34] : we_[33:32]; wire wskip = ~wh & (we_[33:32] == 0), wlasth = wh | (we_[35:34] == 0) | wskip;
    wire sh_now = (scr_need == 2'b10) | sh; assign scr_ack = do_s & (sh_now | (scr_need == 2'b01));
    always @(posedge mclk)
        if (rst) begin s_a <= 0; s_do <= 0; s_doe <= 0; s_we <= 0; s_oe <= 0; s_be <= 0; own1 <= 0; own2 <= 0; wrp <= 0; wh <= 0; rh <= 0; sh <= 0; end
        else begin
            s_we <= 0; s_doe <= 0; s_oe <= 0; own1 <= N; own2 <= own1;
            if (do_s) begin s_a <= {1'b0, scr_o, sh_now}; s_oe <= 1; s_be <= 3; own1 <= sh_now ? SH : SL; sh <= ~scr_ack; end
            else if (do_r) begin s_a <= {1'b0, r_offn, rh}; s_oe <= 1; s_be <= 3; own1 <= rh ? RDH : RDL; rh <= ~rh; end
            else if (do_w) begin s_a <= {1'b0, we_[51:36], wh | wskip}; s_do <= (wh | wskip) ? we_[31:16] : we_[15:0]; s_be <= wskip ? we_[35:34] : wbh; s_we <= 1; s_doe <= 1; own1 <= WR;
                if (wlasth) begin wh <= 0; wrp <= wrp + 1'b1; end else wh <= 1; end
        end
    // reads by the 486: after every write before it
    wire q_empty = (wn == 0) & ~p1_v & ~p2_v; assign r_now = memr & q_empty & (rs == 0); assign r_offn = ch4 ? obase : oer ? obase | {ohh, 1'b0} : obase | oln; wire [31:0] rl = {sdr, lo}; reg [1:0] rs; reg [31:0] rq; reg rtog; assign rd_last = (own2 == RDH); reg [7:0] cmp; reg [31:0] rw; integer jc;
    always @* begin cmp = 8'hFF; for (jc = 0; jc < 4; jc = jc + 1) if (gr[7][jc]) cmp = cmp & ~(rl[8*jc +: 8] ^ {8{gr[2][jc]}}); end
    always @(posedge mclk)
        if (rst) begin rs <= 0; r_go <= 0; r_off <= 0; lat <= 0; lo <= 0; rq <= 0; rtog <= 0; end
        else begin
            if (own2 == RDL) lo <= sdr; if (own2 == RDH) lat <= {sdr, lo};
            case (rs) 0: if (r_now) begin r_go <= 1; rs <= 1; end default: ; endcase
            if (do_r & rh) r_go <= 0; if (rd_last) rs <= 0;
            if (rd_last) for (jr = 0; jr < 4; jr = jr + 1) if (ch4 ? ol[jr] : oer ? (jr[1] == ohh) : (jr == oln)) rq[8*jr +: 8] <= ch4 ? rl[8*jr +: 8] : oer ? rl[8*{gr[4][1], jr[0]} +: 8] : gr[5][3] ? cmp : rl[8*gr[4][1:0] +: 8];
            if (ior) rq[8*oln +: 8] <= ioq;
            if (ob & ~ow & step & (orest == 0)) rtog <= ~rtog;
        end
    reg [1:0] rt; always @(posedge hclk) begin rt <= {rt[0], rtog}; h_done <= rt[1] ^ rt[0]; if (rt[1] ^ rt[0]) h_q <= rq; end
    // ---- the screen ----
    reg [15:0] pacc; reg ce; always @(posedge mclk) if (rst) begin pacc <= 0; ce <= 0; end else {ce, pacc} <= pacc + (misc[2] ? 16'd37123 : 16'd32998);      // 28.32 or 25.175 MHz
    reg half; wire dce = ce & (~sr[1][3] | half); reg [3:0] dot; reg [7:0] hc; reg [9:0] vc; reg [4:0] row; reg [15:0] line, addr; reg [4:0] blink; reg [2:0] pan; reg dbl;
    wire last_dot = (dot == (sr[1][0] ? 7 : 8)); wire [9:0] vt = {cr[7][5], cr[7][0], cr[6]}, vd = {cr[7][6], cr[7][1], cr[18]}, vs = {cr[7][7], cr[7][2], cr[16]}, lc = {cr[9][6], cr[7][4], cr[24]};
    wire hact = (hc <= cr[1]), vact = (vc <= vd); wire eol = dce & last_dot & (hc == cr[0] + 8'd4); assign vbl_s = (vc >= vs) & (vc < vs + 2); assign dis_s = hact & vact;
    wire txt = ~gr[6][0]; wire [15:0] ma = cr[23][6] ? addr : {addr[14:0], cr[23][5] ? addr[15] : addr[13]}; wire [15:0] mb = {ma[15], cr[23][1] ? ma[14] : row[1], cr[23][0] ? ma[13] : row[0], ma[12:0]};
    reg [1:0] fs; reg [15:0] ca; reg [31:0] fw_; reg [7:0] font; reg fgot; reg [31:0] nxt; reg [7:0] nfont, natt; reg ncur; reg [15:0] sa_;
    assign scr_req = (fs == 1) | (fs == 3); assign scr_o = (fs == 3) ? {sr[3][4], sr[3][1:0], ca[7:0], row} : mb; assign scr_need = (fs == 3) ? 2'b10 : txt ? 2'b01 : 2'b11;
    reg [31:0] sh4; reg [3:0] dv; reg [7:0] sa8; reg cur; reg [1:0] act; wire [7:0] at8 = natt;
    wire curp = (addr == {cr[14], cr[15]}) & (row >= cr[10][4:0]) & (row <= cr[11][4:0]) & ~cr[10][5] & blink[3];
    always @(posedge mclk)
        if (rst) begin half <= 0; dot <= 0; hc <= 0; vc <= 0; row <= 0; line <= 0; addr <= 0; blink <= 0; fs <= 0; ca <= 0; fw_ <= 0; nxt <= 0; sh4 <= 0; natt <= 0; ncur <= 0; act <= 0; dbl <= 0; px_v <= 0; font <= 0; end
        else begin
            if (ce) half <= ~half; px_v <= ce;
            if (own2 == SL) begin fw_[15:0] <= sdr; ca <= sdr; end if (own2 == SH) begin if (txt) font <= sdr[7:0]; else fw_[31:16] <= sdr; end
            case (fs) 1: if (scr_ack) fs <= txt ? 2 : 0; 2: if (own2 == SL) fs <= 3; 3: if (scr_ack) fs <= 0; default: ; endcase
            if (dce) begin
                dot <= last_dot ? 4'd0 : dot + 1'b1;
                if (gr[5][6]) begin if (dot[0] | ~ar[16][3]) sh4 <= sh4 >> 8; end else sh4 <= {sh4[30:24], 1'b0, sh4[22:16], 1'b0, sh4[14:8], 1'b0, sh4[6:0], 1'b0};
                if (last_dot) begin
                    hc <= eol ? 8'd0 : hc + 1'b1; act <= {act[0], hact & vact};
                    sh4 <= txt ? {24'd0, font} : fw_; natt <= ca[15:8]; ncur <= curp;
                    if (hact & vact) begin fs <= 1; if (hc != 0) addr <= addr + 1'b1; end
                end
                if (eol) begin
                    dbl <= cr[9][7] & ~dbl;
                    if (vc == vt + 1) begin vc <= 0; row <= cr[8][4:0]; line <= {cr[12], cr[13]}; addr <= {cr[12], cr[13]}; blink <= blink + 1'b1; dbl <= 0; end
                    else begin vc <= vc + 1'b1; if (vc == lc) begin line <= 0; addr <= 0; row <= 0; end else if (~(cr[9][7] & ~dbl)) begin if (row == cr[9][4:0]) begin row <= 0; line <= line + {cr[19], 1'b0}; addr <= line + {cr[19], 1'b0}; end else begin row <= row + 1'b1; addr <= line; end end else addr <= line; end
                end
            end
            // colour number
            begin : attr reg [3:0] c; reg on; c = {sh4[31], sh4[23], sh4[15], sh4[7]}; on = sh4[7] | ncur;
                if (txt) c = on ? natt[3:0] : {natt[7] & ~ar[16][3], natt[6:4]};
                px <= pmask & (gr[5][6] ? sh4[7:0] : {ar[20][3:2], ar[16][7] ? ar[20][1:0] : ar[c & ar[18][3:0]][5:4], ar[c & ar[18][3:0]][3:0]}); end
            px_de <= act[1]; px_hs <= (hc >= cr[4]) & (hc < cr[4] + 8); px_vs <= vbl_s;
        end
endmodule
`default_nettype wire
