// The PC/AT chipset as the CPU sees it: byte-wide I/O registers behind one simple port.
`default_nettype none
module chipset (
    input  wire [2:0]  banks,                               // memory fitted, in 8 MB steps
    input  wire        clk, rst, tick_pit, tick_32k,
    // register access: hold a and d; rd or wr for one clock. q is right two clocks after a.
    input  wire [15:0] a, input wire rd, wr, input wire [7:0] d, output reg [7:0] q,
    output wire        hit,                                 // the port in a belongs to this module
    // interrupts
    input  wire [15:0] isa_irq,                             // levels, bit 0 = IOCHCK
    input  wire        irq3_stb, irq7_stb, key_stb, input wire [7:0] key, output wire key_ack,
    output wire        intr, output reg nmi, input wire inta, output wire [7:0] vec,
    output wire        a20, cpu_reset, speaker, output reg [7:0] post,
    // DMA
    input  wire [7:0]  drq,
    output wire        m_req, m_we, output wire [23:0] m_addr, output wire [1:0] m_be, output wire [15:0] m_wd,
    input  wire        m_ack, input wire [15:0] m_rd,
    output wire        i_req, i_we, output wire [2:0] i_ch, output wire i_tc, output wire [15:0] i_wd,
    input  wire        i_ack, input wire [15:0] i_rd
);
    wire lo   = (a[15:8] == 0);
    wire s_d1 = lo & (a[7:4] == 0),        s_p1 = lo & (a[7:1] == 7'h10), s_t = lo & (a[7:2] == 6'h10);
    wire s_kb = lo & ((a[7:0] == 8'h60) | (a[7:0] == 8'h64)), s_61 = lo & (a[7:0] == 8'h61);
    wire s_rt = lo & (a[7:1] == 7'h38),    s_pg = lo & (a[7:4] == 8),     s_92 = lo & (a[7:0] == 8'h92);
    wire s_p2 = lo & (a[7:1] == 7'h50),    s_d2 = lo & (a[7:5] == 3'b110), s_f0 = lo & (a[7:1] == 7'h78);
    assign hit = s_d1 | s_p1 | s_t | s_kb | s_61 | s_rt | s_pg | s_92 | s_p2 | s_d2 | s_f0;

    wire [7:0] q_t, q_p, q_k, q_r, q_d; wire [2:0] tout; wire [15:0] taken; wire irq1, irq8, k_a20, k_rst;
    reg [3:0] p61; reg nmi_off, chk; reg [6:0] idx; reg a92, r92; reg t1_d, rf;
    pit8254 u_t (.clk(clk), .rst(rst), .tick(tick_pit), .a(a[1:0]), .rd(rd & s_t), .wr(wr & s_t), .d(d), .q(q_t), .gate2(p61[0]), .out(tout));
    kbc8042 u_k (.clk(clk), .rst(rst), .is64(a[2]), .rd(rd & s_kb), .wr(wr & s_kb), .d(d), .q(q_k), .key_stb(key_stb), .key(key),
        .key_ack(key_ack), .irq1(irq1), .a20(k_a20), .cpu_reset(k_rst));
    rtc_cmos u_r (.banks(banks), .clk(clk), .rst(rst), .t32k(tick_32k), .idx(idx), .rd(rd & s_rt & a[0]), .wr(wr & s_rt & a[0]), .d(d), .q(q_r), .irq(irq8));
    reg am3, am7;                                           // requests from the Amiga stay up until taken
    always @(posedge clk)
        if (rst) begin am3 <= 0; am7 <= 0; end
        else begin am3 <= irq3_stb | (am3 & ~taken[3]); am7 <= irq7_stb | (am7 & ~taken[7]); end
    // IRQ13: the 486's FERR#, active low, comes in with the ISA lines. Nothing until it has once been seen high.
    reg f_ok, ferr; always @(posedge clk) if (rst) begin f_ok <= 0; ferr <= 0; end else begin f_ok <= f_ok | isa_irq[13]; ferr <= f_ok & ~isa_irq[13]; end
    wire [15:0] ir = {isa_irq[15:14], ferr, isa_irq[12:9], irq8, isa_irq[7] | am7, isa_irq[6:4], isa_irq[3] | am3, 1'b0, irq1, tout[0]};
    pic_pair u_p (.clk(clk), .rst(rst), .sel2(s_p2), .a0(a[0]), .rd(rd & (s_p1 | s_p2)), .wr(wr & (s_p1 | s_p2)), .d(d), .q(q_p),
        .ir(ir), .inta(inta), .intr(intr), .vec(vec), .taken(taken));
    dma8237 u_d (.clk(clk), .rst(rst), .sel1(s_d1), .sel2(s_d2), .selp(s_pg), .rd(rd), .wr(wr), .a(s_d2 ? a[4:1] : a[3:0]), .d(d), .q(q_d),
        .drq(drq), .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_be(m_be), .m_wd(m_wd), .m_ack(m_ack), .m_rd(m_rd),
        .i_req(i_req), .i_we(i_we), .i_ch(i_ch), .i_tc(i_tc), .i_wd(i_wd), .i_ack(i_ack), .i_rd(i_rd));
    assign a20 = k_a20 | a92; assign cpu_reset = k_rst | r92; assign speaker = tout[2] & p61[1];
    wire chk_in = isa_irq[0] & ~p61[3];
    always @(posedge clk)
        if (rst) begin p61 <= 0; nmi_off <= 1; idx <= 0; a92 <= 0; r92 <= 0; t1_d <= 0; rf <= 0; post <= 0; nmi <= 0; q <= 8'hFF; end
        else begin
            r92 <= 0; t1_d <= tout[1]; if (tout[1] & ~t1_d) rf <= ~rf;
            nmi <= chk_in & ~nmi_off;
            if (wr & s_61) p61 <= d[3:0];
            if (wr & s_rt & ~a[0]) begin idx <= d[6:0]; nmi_off <= d[7]; end
            if (wr & s_92) begin a92 <= d[1]; r92 <= d[0]; end
            if (wr & s_pg & (a[3:0] == 0)) post <= d;
            q <= s_t ? q_t : (s_p1 | s_p2) ? q_p : s_kb ? q_k : s_61 ? {1'b0, chk_in, tout[2], rf, p61} : s_rt ? (a[0] ? q_r : 8'hFF) :
                 s_92 ? {6'd0, a92, 1'b0} : (s_d1 | s_d2 | s_pg) ? q_d : 8'hFF;
        end
endmodule
`default_nettype wire
