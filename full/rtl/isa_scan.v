// Reads DRQ and the interrupt lines through three 74LVC165A in a chain (3 FPGA pins).
// First bit out first: drq[7] ... drq[0], irq[15] ... irq[0]. 80 ns a bit, 2 us a scan.
// restart begins a new scan at once, so that drq_new marks a DRQ sampled after that moment.
`default_nettype none
module isa_scan (
    input wire clk, rst, restart, output reg sh_ld_n, sh_clk, input wire sh_d,
    output reg [7:0] drq, output reg drq_new, output reg [15:0] irq, output reg seen     // seen: irq holds a whole scan
);
    reg [1:0] div; reg [4:0] n; reg [23:0] sr; reg d1, d2;
    always @(posedge clk) begin d1 <= sh_d; d2 <= d1; end
    always @(posedge clk)
        if (rst | restart) begin div <= 0; n <= 0; sh_ld_n <= 1; sh_clk <= 0; drq_new <= 0; if (rst) begin drq <= 0; irq <= 0; sr <= 0; seen <= 0; end end
        else begin
            div <= div + 1'b1; drq_new <= 0;
            if (n == 0) begin sh_ld_n <= 0; sh_clk <= 0; if (div == 3) n <= 1; end
            else begin
                sh_ld_n <= 1;
                sh_clk  <= (div == 0) & (n != 1);
                if (div == 0 && n != 1) sr <= {sr[22:0], d2};
                if (div == 1 && n == 9) begin drq <= sr[7:0]; drq_new <= 1; end
                if (div == 3) begin if (n == 25) begin n <= 0; irq <= sr[15:0]; seen <= 1; end else n <= n + 1'b1; end
            end
        end
endmodule
`default_nettype wire
