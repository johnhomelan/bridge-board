// The CPU FPGA's part of the VGA. The VGA itself is another chip on the same bus (fpga_video.v); this one must know which cycles are for it, and
// keeps a copy of what a 256-colour program sees, so that reads need not go there.
//
// The copy holds the four bytes of a word, each with a ninth bit; the four ninth bits are the number of the 64 KB bank and a one for "valid". A write goes
// into the copy if it is a whole word or the word is there already; an answer from the video chip always does. Whatever changes video memory in some
// other way makes all of it invalid, which takes 16384 clocks; the copy is not used meanwhile.
//
// A read from the copy does not load the VGA's latches. No program is known that reads in a 256-colour mode of the BIOS and then uses them in another.
`default_nettype none
module vga_host (
    input  wire        clk, rst, on,
    // the address of the cycle, from the clock after its first
    input  wire [24:2] a, input wire q31, mio, dc, wr, m_mda, m_cga, buf_a0,
    output wire        hit,                                   // this cycle is for the video chip
    output wire        cand,                                  // ... and the copy may know the answer: look at ok, two clocks after a
    output reg         ok, output wire [31:0] q,              // q: one clock after a
    input  wire        take, input wire [3:0] be, input wire [31:0] d       // the data of a cycle for the video chip are on the bus, written or read
);
    reg m_on, col, ch4; reg [1:0] win; reg [2:0] si; reg [3:0] gi, xi, mask; reg x_en, x8, lfb; reg [3:0] bank;
    wire io = on & ~mio & dc & (a[15:10] == 0);
    wire io3 = io & ((a[9:4] == 6'h3C) | ((a[9:4] == (col ? 6'h3D : 6'h3B)) & (a[3:2] == 1 | a[3:2] == 2) & ~(col ? m_cga : m_mda)));
    wire iox = io & ((a[9:2] == 8'h73) | (a[9:2] == 8'h74));  // 1CE, 1CF, 1D0
    wire lin = on & mio & q31 & (a[24:20] == 0) & x_en & lfb;                           // the whole memory at E0000000, when a program has asked for it
    wire mem = lin | on & m_on & mio & ~q31 & ~(x_en & lfb) & (a[24:17] == 8'h05) & ((win == 0) | (win == 1 & ~a[16]) | (win == 2 & a[16:15] == 2) | (win == 3 & a[16:15] == 3)) &
        ~(buf_a0 & ~a[16]) & ~(m_mda & (a[16:13] == 4'b1000)) & ~(m_cga & (a[16:15] == 3));
    assign hit = mem | io3 | iox;
    // ---- what must be known of the registers ----
    reg t; reg [15:2] ta; reg [3:0] tb; reg [31:0] td; reg tio, twr, tmem; reg sweep_go; reg [31:0] dn; always @(negedge clk) dn <= d;     // in the middle of the clock: at its end the 486 lets go
    wire pk = x_en & x8, flat = pk | ch4; wire [7:0] ix4 = tb[0] ? td[7:0] : si;
    always @(posedge clk) begin
        t <= take; ta <= a[15:2]; tb <= be; td <= dn; tio <= io3 | iox; tmem <= mem; twr <= wr; sweep_go <= 0;
        if (rst) begin t <= 0; m_on <= 0; col <= 0; ch4 <= 0; win <= 0; si <= 0; gi <= 0; xi <= 0; mask <= 0; x_en <= 0; lfb <= 0; x8 <= 1; bank <= 0; end
        else if (t & tio & twr) case (ta[9:2])
            8'hF0: if (tb[2]) {m_on, col} <= td[17:16];      // 3C2
            8'hF1: begin if (tb[0]) si <= td[2:0]; if (tb[1]) case (ix4[2:0]) 2: mask <= td[11:8]; 4: ch4 <= td[11]; default: ; endcase end
            8'hF3: begin if (tb[2]) gi <= td[19:16]; if (tb[3] & ((tb[2] ? td[19:16] : gi) == 6)) win <= td[27:26]; end
            8'h73: begin if (tb[2]) xi <= td[19:16]; else if (tb[3]) case (xi) 3: x8 <= (td[28:24] != 4); 4: begin x_en <= td[24]; lfb <= td[30]; sweep_go <= 1; if (td[24] & ~x_en) bank <= 0; end 5: bank <= td[27:24]; default: ; endcase end
            default: ;
        endcase
    end
    // ---- the copy ----
    wire [3:0] bnk = lfb ? a[19:16] : bank; wire [2:0] bk = pk ? bnk[2:0] : 3'd0; wire [15:2] ca = {a[15] & (pk | ~win[1]), a[14:2]};
    reg [13:0] sw; reg swept; wire [35:0] ro;
    assign q = {ro[34:27], ro[25:18], ro[16:9], ro[7:0]}; wire [3:0] tag = {ro[35], ro[26], ro[17], ro[8]}; wire same = (tag == {1'b1, bk}); reg th;
    reg use_; always @(posedge clk) use_ <= flat & swept & ~sweep_go;
    assign cand = use_ & mem & ~wr & ~(pk & bnk[3]);
    wire [3:0] lanes = twr ? tb & (pk ? 4'hF : mask) : 4'hF;
    // The 486 may read again at once: what it wrote must be in the copy two clocks after BRDY#
    wire put = t & tmem & flat & ~(pk & bnk[3]); wire [3:0] wb = put ? (((lanes == 4'hF) | th) ? lanes : 4'h0) : swept ? 4'h0 : 4'hF;
    wire [15:2] wa = put ? {ta[15] & (pk | ~win[1]), ta[14:2]} : sw; wire [35:0] wd = put ? {1'b1, td[31:24], bk[2], td[23:16], bk[1], td[15:8], bk[0], td[7:0]} : 36'd0;
    always @(posedge clk) begin
        ok <= same; th <= same;
        if (rst | sweep_go | (t & tmem & twr & ~flat)) begin sw <= 0; swept <= 0; end
        else if (~put & ~swept) begin sw <= sw + 1'b1; swept <= &sw; end
    end
    vga_copy u_m (.clk(clk), .we(wb), .wa(wa), .wd(wd), .ra(ca), .q(ro));
endmodule
module vga_copy (input wire clk, input wire [3:0] we, input wire [13:0] wa, ra, input wire [35:0] wd, output wire [35:0] q);
    genvar g;
    generate for (g = 0; g < 4; g = g + 1) begin : lane
        (* ram_style = "block", no_rw_check *) reg [8:0] m [0:16383]; reg [8:0] o; assign q[9*g +: 9] = o;
        always @(posedge clk) begin if (we[g]) m[wa] <= wd[9*g +: 9]; o <= m[ra]; end
    end endgenerate
endmodule
`default_nettype wire
