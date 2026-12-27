// Zorro II autoconfig. The defaults are an A2386SX-compatible bridgeboard:
// manufacturer 513, product 0x67 (103), 512 kB. ID bytes match WinUAE's table.
`default_nettype none
module z2_autoconfig #(
    parameter [7:0]  TYPE = 8'hC4, PRODUCT = 8'h67, FLAGS = 8'h80,
    parameter [15:0] MFR  = 16'h0201
) (
    input  wire       clk, rst,
    input  wire       io_space,    // clears the "prefers the 8 MB memory space" flag
    input  wire       wr,          // one-clock write strobe, already decoded to $E8xxxx
    input  wire       cycle_end,   // one clock when /AS goes away
    input  wire [6:1] a,
    input  wire       uds,         // high byte lane active
    input  wire [3:0] d,           // D15-D12
    output reg  [3:0] nib,         // to D15-D12
    output reg  [7:0] base,        // A23-A16
    output reg        configured,
    output reg        shutup
);
    reg [3:0] lo;
    reg pend_cfg, pend_shut;

    // Everything except registers 00/02 and 40/42 is stored inverted.
    always @* case ({a, 1'b0})
        7'h00: nib = TYPE[7:4];
        7'h02: nib = TYPE[3:0];
        7'h04: nib = ~PRODUCT[7:4];
        7'h06: nib = ~PRODUCT[3:0];
        7'h08: nib = ~{FLAGS[7] & ~io_space, FLAGS[6:4]};
        7'h0A: nib = ~FLAGS[3:0];
        7'h10: nib = ~MFR[15:12];
        7'h12: nib = ~MFR[11:8];
        7'h14: nib = ~MFR[7:4];
        7'h16: nib = ~MFR[3:0];
        7'h40, 7'h42: nib = 4'h0;     // no autoconfig interrupt status
        default: nib = 4'hF;
    endcase

    always @(posedge clk)
        if (rst) begin
            base <= 0; lo <= 0;
            configured <= 0; shutup <= 0; pend_cfg <= 0; pend_shut <= 0;
        end else begin
            if (wr && uds) case ({a, 1'b0})
                7'h4A: lo <= d;                                 // low nibble comes first
                7'h48: begin base <= {d, lo}; pend_cfg <= 1; end
                7'h4C: pend_shut <= 1;
                default: ;
            endcase
            // Switch address decoding only between bus cycles.
            if (cycle_end) begin
                if (pend_cfg)  configured <= 1;
                if (pend_shut) shutup     <= 1;
                pend_cfg <= 0; pend_shut <= 0;
            end
        end
endmodule
`default_nettype wire
