// Point-to-point link between the two FPGAs: 6 wires each way, both on the same 50 MHz clock.
// A packet is N groups of 6 bits. The first bit of a packet is 1; the wires are 0 when idle.
`default_nettype none
module link_tx #(parameter N = 9) (
    input  wire clk, rst, valid, input wire [6*N-2:0] data, output wire ready, output reg [5:0] pin
);
    reg [6*N-7:0] sr; reg [3:0] n;
    assign ready = (n == 0);
    always @(posedge clk)
        if (rst) begin n <= 0; pin <= 0; sr <= 0; end
        else if (n == 0) begin
            pin <= valid ? {1'b1, data[6*N-2 -: 5]} : 6'd0;
            sr  <= data[6*N-7:0];
            if (valid) n <= N - 1;
        end else begin pin <= sr[6*N-7 -: 6]; sr <= {sr[6*N-13:0], 6'd0}; n <= n - 1'b1; end
endmodule
module link_rx #(parameter N = 9) (
    input  wire clk, rst, input wire [5:0] pin, output reg valid, output reg [6*N-2:0] data
);
    reg [5:0] p; reg [3:0] n;
    always @(posedge clk) begin
        p <= pin; valid <= 0;                            // the pin register sits in the pad
        if (rst) n <= 0;
        else if (n == 0) begin if (p[5]) begin data <= {{(6*N-6){1'b0}}, p[4:0]}; n <= N - 1; end end
        else begin data <= {data[6*N-8:0], p}; n <= n - 1'b1; valid <= (n == 1); end
    end
endmodule
`default_nettype wire
