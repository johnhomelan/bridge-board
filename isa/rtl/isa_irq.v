// Reads the ISA interrupt lines through two 74LVC165A shift registers (3 FPGA pins).
// Order, first bit out first: irq[15] ... irq[0]. A scan takes about 1.4 us.
`default_nettype none
module isa_irq (
    input  wire        clk, rst,
    output reg         sh_ld_n, sh_clk,
    input  wire        sh_d,
    output reg  [15:0] level,
    output reg  [15:0] rise            // one-clock pulses
);
    reg [1:0] div; reg [4:0] bitn; reg [15:0] sr, prev; reg d1, d2, seen;
    always @(posedge clk) begin d1 <= sh_d; d2 <= d1; end
    always @(posedge clk)
        if (rst) begin div <= 0; bitn <= 0; sr <= 0; prev <= 0; sh_ld_n <= 0; sh_clk <= 0; level <= 0; rise <= 0; seen <= 0; end
        else begin
            rise <= 0; div <= div + 1'b1;
            if (bitn == 0) begin                       // parallel load
                sh_ld_n <= 0; sh_clk <= 0;
                if (div == 3) begin bitn <= 1; end
            end else begin
                sh_ld_n <= 1;
                sh_clk  <= (div == 0) & (bitn != 1);   // first bit is there already
                if (div == 3) begin end
                if (div == 0 && bitn != 1) sr <= {sr[14:0], d2};
                if (div == 3) begin
                    if (bitn == 17) begin
                        bitn <= 0; level <= sr; prev <= sr; seen <= 1;
                        if (seen) rise <= sr & ~prev;
                    end else bitn <= bitn + 1'b1;
                end
            end
        end
endmodule
`default_nettype wire
