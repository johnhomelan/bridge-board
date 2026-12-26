// The AT's two 8259A interrupt controllers, cascaded on IR2. Edge triggered, fixed priority.
// Left out: rotating priority, polling, special mask, 8080 mode.
`default_nettype none
module pic1 (
    input wire clk, rst, input wire a0, rd, wr, input wire [7:0] d, output wire [7:0] q,
    input wire [7:0] ir, input wire ack,                    // ack: one clock, takes the winning request
    output wire irq, output wire [2:0] win, output wire [7:0] vec, output reg [7:0] taken
);
    reg [7:0] irr, isr, imr, ir_d; reg [4:0] base; reg [2:0] init; reg icw4, single, aeoi, rd_isr;
    function [2:0] low(input [7:0] v); integer k; begin low = 7; for (k = 7; k >= 0; k = k - 1) if (v[k]) low = k; end endfunction
    wire [7:0] want = irr & ~imr;
    assign win  = low(want);
    assign irq  = (init == 0) & |want & (~|isr | (win < low(isr)));
    assign vec  = {base, irq ? win : 3'd7};                 // nothing left: spurious level 7
    assign q    = a0 ? imr : rd_isr ? isr : irr;
    always @(posedge clk)
        if (rst) begin irr <= 0; isr <= 0; imr <= 8'hFF; ir_d <= 0; base <= 0; init <= 0; icw4 <= 0; single <= 0; aeoi <= 0; rd_isr <= 0; taken <= 0; end
        else begin
            ir_d <= ir; taken <= 0;
            irr  <= (irr | (ir & ~ir_d)) & ir;              // a request that goes away early is forgotten
            if (ack & irq) begin
                irr[win] <= 0; taken[win] <= 1;
                if (~aeoi) isr[win] <= 1;
            end
            if (wr & ~a0 & d[4]) begin                      // ICW1
                init <= 1; icw4 <= d[0]; single <= d[1]; imr <= 0; isr <= 0; irr <= 0; aeoi <= 0; rd_isr <= 0;
            end else if (wr & a0 & (init == 1)) begin base <= d[7:3]; init <= single ? (icw4 ? 3'd3 : 3'd0) : 3'd2; end
            else if (wr & a0 & (init == 2)) init <= icw4 ? 3'd3 : 3'd0;
            else if (wr & a0 & (init == 3)) begin aeoi <= d[1]; init <= 0; end
            else if (wr & a0) imr <= d;
            else if (wr & ~d[3]) begin                      // OCW2
                if (d[5]) begin if (d[6]) isr[d[2:0]] <= 0; else if (|isr) isr[low(isr)] <= 0; end
            end else if (wr & d[1]) rd_isr <= d[0];         // OCW3
        end
endmodule
module pic_pair (
    input wire clk, rst, input wire sel2, a0, rd, wr, input wire [7:0] d, output wire [7:0] q,
    input wire [15:0] ir, input wire inta,                  // inta: one clock, the second acknowledge cycle
    output wire intr, output wire [7:0] vec, output wire [15:0] taken
);
    wire i2; wire [2:0] w1, w2; wire [7:0] v1, v2, q1, q2, t1, t2;
    wire casc = intr & (w1 == 2);
    pic1 u1 (.clk(clk), .rst(rst), .a0(a0), .rd(rd & ~sel2), .wr(wr & ~sel2), .d(d), .q(q1), .ir({ir[7:3], i2, ir[1:0]}),
        .ack(inta), .irq(intr), .win(w1), .vec(v1), .taken(t1));
    pic1 u2 (.clk(clk), .rst(rst), .a0(a0), .rd(rd & sel2), .wr(wr & sel2), .d(d), .q(q2), .ir(ir[15:8]),
        .ack(inta & casc), .irq(i2), .win(w2), .vec(v2), .taken(t2));
    assign q = sel2 ? q2 : q1; assign vec = casc ? v2 : v1; assign taken = {t2, t1};
endmodule
`default_nettype wire
