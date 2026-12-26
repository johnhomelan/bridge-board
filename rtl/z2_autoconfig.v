// Zorro II autoconfig for an A2386SX-compatible bridgeboard.
// Manufacturer 513, product 0x67 (103), 512 kB. ID bytes match WinUAE's table.
`default_nettype none
module z2_autoconfig (
    input  wire       clk, rst,
    input  wire       wr,          // one-clock write strobe, already decoded to $E8xxxx
    input  wire       cycle_end,   // one clock when /AS goes away
    input  wire [6:1] a,
    input  wire       uds,         // high byte lane active
    input  wire [3:0] d,           // D15-D12
    output reg  [3:0] nib,         // to D15-D12
    output reg  [4:0] base,        // A23-A19
    output reg        configured,
    output reg        shutup
);
    reg a19, pend_cfg, pend_shut;

    // Everything except registers 00/02 and 40/42 is stored inverted.
    always @* case ({a, 1'b0})
        7'h00: nib = 4'hC;            // er_Type 0xC4: Zorro II, 512 kB
        7'h02: nib = 4'h4;
        7'h04: nib = ~4'h6;           // product 0x67
        7'h06: nib = ~4'h7;
        7'h08: nib = ~4'h8;           // flags 0x80: prefers the 8 MB space
        7'h12: nib = ~4'h2;           // manufacturer 0x0201 = 513
        7'h16: nib = ~4'h1;
        7'h40, 7'h42: nib = 4'h0;     // no autoconfig interrupt status
        default: nib = 4'hF;
    endcase

    always @(posedge clk)
        if (rst) begin
            base <= 0; a19 <= 0;
            configured <= 0; shutup <= 0; pend_cfg <= 0; pend_shut <= 0;
        end else begin
            if (wr && uds) case ({a, 1'b0})
                7'h4A: a19 <= d[3];                              // low nibble comes first
                7'h48: begin base <= {d, a19}; pend_cfg <= 1; end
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
