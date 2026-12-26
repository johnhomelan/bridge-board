// 128 kB true dual-port RAM, 64K x 16 with byte enables.
// Lane 0 holds even PC addresses, lane 1 odd ones.
`default_nettype none
module janus_ram_lane (
    input  wire clk,
    input  wire a_we, input wire [15:0] a_addr, input wire [7:0] a_d, output reg [7:0] a_q,
    input  wire b_we, input wire [15:0] b_addr, input wire [7:0] b_d, output reg [7:0] b_q
);
    (* ram_style = "block", no_rw_check *) reg [7:0] mem [0:65535];
    always @(posedge clk) if (a_we) mem[a_addr] <= a_d; else a_q <= mem[a_addr];
    always @(posedge clk) if (b_we) mem[b_addr] <= b_d; else b_q <= mem[b_addr];
endmodule

module janus_ram (
    input  wire clk,
    input  wire [1:0] a_we, input wire [15:0] a_addr, input wire [15:0] a_d, output wire [15:0] a_q,
    input  wire [1:0] b_we, input wire [15:0] b_addr, input wire [15:0] b_d, output wire [15:0] b_q
);
    genvar g;
    generate for (g = 0; g < 2; g = g + 1) begin : lane
        janus_ram_lane u (.clk(clk),
            .a_we(a_we[g]), .a_addr(a_addr), .a_d(a_d[8*g +: 8]), .a_q(a_q[8*g +: 8]),
            .b_we(b_we[g]), .b_addr(b_addr), .b_d(b_d[8*g +: 8]), .b_q(b_q[8*g +: 8]));
    end endgenerate
endmodule
`default_nettype wire
