// 16 KB of the SRAM's contents close to the 486: 1024 lines of 16 bytes, each with one place to be (direct mapped). Only what the 486 may cache itself gets in, and the
// SRAM is always written too, so nothing ever has to be written back. Everything is read at the clock edge and out a clock later.
`default_nettype none
module line_cache (
    input  wire        clk,
    input  wire [24:2] a, input wire [1:0] n, output wire hit, output reg [31:0] q,       // is the line of a here; word a ^ n of it
    input  wire        d_we, input wire [13:2] d_a, input wire [3:0] d_be, input wire [31:0] d_d,
    input  wire        t_we, input wire [13:4] t_a, input wire t_v, input wire [24:14] t_d
);
    (* ram_style = "block", no_rw_check *) reg [11:0] tag [0:1023]; reg [11:0] tq; assign hit = (tq == {1'b1, a[24:14]});
    always @(posedge clk) begin if (t_we) tag[t_a] <= {t_v, t_d}; tq <= tag[a[13:4]]; end
    genvar g; generate for (g = 0; g < 4; g = g + 1) begin : lane
        (* ram_style = "block", no_rw_check *) reg [7:0] m [0:4095];
        always @(posedge clk) begin if (d_we & d_be[g]) m[d_a] <= d_d[8*g +: 8]; q[8*g +: 8] <= m[{a[13:4], a[3:2] ^ n}]; end
    end endgenerate
endmodule
`default_nettype wire
