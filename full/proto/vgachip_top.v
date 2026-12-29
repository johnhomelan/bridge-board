// pins as on the board: shared 486 bus, SRAM, wires to the Pico
module vtop(input wire hclk, mclk, cclk, h_sel, h_io, h_wr, input wire [16:0] h_a, input wire [3:0] h_be, inout wire [31:0] h_d, output wire h_room, h_done, output wire [17:0] s_a, inout wire [15:0] s_d, output wire s_we_n, s_oe_n, output wire [1:0] s_be_n, output reg [7:0] pd, output reg [1:0] pc);
  reg [7:0] por = 0; always @(posedge mclk) if (~&por) por <= por + 1'b1; wire rst = ~&por;
  wire [31:0] hq; wire [15:0] sdo; wire doe, we, oe; wire [1:0] be; wire [7:0] px; wire pv, de, hs, vs, pw; wire [7:0] pn; wire [17:0] pdd; reg drv;
  always @(posedge hclk) drv <= h_done ? 1'b1 : h_sel ? 1'b0 : drv; assign h_d = drv ? hq : 32'bz; assign s_d = doe ? sdo : 16'bz; assign s_we_n = ~(we & cclk); assign s_oe_n = ~oe; assign s_be_n = ~be;
  vgachip u(.hclk(hclk),.mclk(mclk),.cclk(cclk),.rst(rst),.h_sel(h_sel),.h_io(h_io),.h_wr(h_wr),.h_a(h_a),.h_be(h_be),.h_d(h_d),.h_q(hq),.h_room(h_room),.h_done(h_done),.s_a(s_a),.s_do(sdo),.s_di(s_d),.s_doe(doe),.s_we(we),.s_oe(oe),.s_be(be),.px(px),.px_v(pv),.px_de(de),.px_hs(hs),.px_vs(vs),.pl_we(pw),.pl_n(pn),.pl_d(pdd));
  reg [25:0] pal; reg [1:0] pp = 0; always @(posedge mclk) begin if (pw) begin pal <= {pn, pdd}; pp <= 3; end if (pv) begin pc[0] <= ~pc[0]; pc[1] <= de; if (de) pd <= px; else begin pd <= pp != 0 ? pal[25:18] : {6'd0, hs, vs}; pal <= pal << 8; if (pp != 0) pp <= pp - 1'b1; end end end
endmodule
