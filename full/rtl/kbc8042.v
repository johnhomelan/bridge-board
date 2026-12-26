// Keyboard controller. Scan codes come from the Amiga through the Janus keyboard register and are
// passed on unchanged. Answers the usual controller and keyboard commands so a BIOS self-test passes.
`default_nettype none
module kbc8042 (
    input wire clk, rst, input wire is64, rd, wr, input wire [7:0] d, output wire [7:0] q,
    input wire key_stb, input wire [7:0] key, output reg key_ack,      // key_ack: the PC has read an Amiga key
    output wire irq1, output reg a20, output reg cpu_reset
);
    reg [7:0] cmdb, out, pend; reg [8:0] fifo [0:7]; reg [2:0] wp, rp; reg obf, ours, sys, was_cmd; reg [7:0] wait_for; reg kbd_param; reg [9:0] gap; reg kp; reg [7:0] kq;
    wire empty = (wp == rp);
    assign q = is64 ? {2'b00, 1'b0, 1'b1, was_cmd, sys, 1'b0, obf} : out;
    assign irq1 = obf & cmdb[0];
    always @(posedge clk)
        if (rst) begin
            cmdb <= 8'h45; out <= 0; wp <= 0; rp <= 0; obf <= 0; ours <= 0; sys <= 0; was_cmd <= 0; wait_for <= 0; kbd_param <= 0;
            key_ack <= 0; a20 <= 1; cpu_reset <= 0; gap <= 0; pend <= 0; kp <= 0; kq <= 0;
        end else begin
            key_ack <= 0; cpu_reset <= 0;
            if (gap != 0) gap <= gap - 1'b1;                 // leave IRQ1 low for a moment between bytes
            if (~obf & ~empty & (gap == 0) & ~(cmdb[4] & fifo[rp][8])) begin
                out <= fifo[rp][7:0]; ours <= fifo[rp][8]; obf <= 1; rp <= rp + 1'b1;
            end
            if (rd & ~is64 & obf) begin obf <= 0; gap <= 10'd1000; key_ack <= ours; end
            if (key_stb) begin kp <= 1; kq <= key; end        // held for a clock in which nothing else writes
            if (wr & is64) begin
                was_cmd <= 1; wait_for <= 0;
                case (d)
                    8'h20: begin fifo[wp] <= {1'b0, cmdb}; wp <= wp + 1'b1; end
                    8'hAA: begin fifo[wp] <= 9'h055; wp <= wp + 1'b1; sys <= 1; end
                    8'hAB, 8'hA9: begin fifo[wp] <= 9'h000; wp <= wp + 1'b1; end
                    8'hAD: cmdb[4] <= 1;  8'hAE: cmdb[4] <= 0;
                    8'hC0: begin fifo[wp] <= 9'h0BF; wp <= wp + 1'b1; end
                    8'hD0: begin fifo[wp] <= {7'b0110011, a20, 1'b1}; wp <= wp + 1'b1; end
                    8'h60, 8'hD1, 8'hD2: wait_for <= d;
                    8'hDD: a20 <= 0;  8'hDF: a20 <= 1;
                    8'hF0, 8'hF2, 8'hF4, 8'hF6, 8'hF8, 8'hFA, 8'hFC, 8'hFE: cpu_reset <= 1;
                    default: ;
                endcase
            end else if (wr) begin
                was_cmd <= 0; wait_for <= 0;
                case (wait_for)
                    8'h60: begin cmdb <= d; sys <= d[2]; end
                    8'hD1: begin a20 <= d[1]; cpu_reset <= ~d[0]; end
                    8'hD2: begin fifo[wp] <= {1'b0, d}; wp <= wp + 1'b1; end
                    default: begin                           // a command for the keyboard itself
                        fifo[wp] <= (d == 8'hEE) ? 9'h0EE : 9'h0FA; wp <= wp + 1'b1; kbd_param <= 0;
                        if (kbd_param) pend <= 0;
                        else if (d == 8'hFF) pend <= 8'hAA;
                        else if (d == 8'hF2) pend <= 8'hAB;
                        else if (d == 8'hED || d == 8'hF0 || d == 8'hF3) kbd_param <= 1;
                    end
                endcase
            end else if (kp & (wp + 3'd1 != rp)) begin
                fifo[wp] <= {1'b1, kq}; wp <= wp + 1'b1; kp <= key_stb;
            end else if (pend != 0) begin
                fifo[wp] <= {1'b0, pend}; wp <= wp + 1'b1; pend <= (pend == 8'hAB) ? 8'h83 : 8'h00;
            end
        end
endmodule
`default_nettype wire
