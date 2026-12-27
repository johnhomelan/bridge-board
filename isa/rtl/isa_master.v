// ISA (AT) bus master for a 50 MHz clock. BCLK = 8.33 MHz.
//
// One request moves a byte or an aligned 16-bit word. The card's own answer (MEMCS16#, IOCS16#)
// decides the width: a word sent to an 8-bit card becomes two 8-bit cycles.
// Standard cycles take 3 BCLK (16-bit) or 6 BCLK (8-bit), longer while IOCHRDY is low.
// 0WS# is ignored, which the bus allows. Bus-master cards are not supported.
//
// With dma high a request is one DMA transfer instead: AEN high, DACK out, no address, and IOR# or
// IOW# only (we = 1 writes to the card). Memory is the caller's business. dma_ch 0-3 are bytes on
// D7-D0, 5-7 are words. Leave dma, dma_ch and dma_tc at 0 if there is no DMA.
//
// Address and data share ad[15:0]; two external latches hold the address:
//   le_hi: ad[7:0] -> A23-A16, ad[8] -> SBHE#      le_lo: ad[15:0] -> SA15-SA0
`default_nettype none
module isa_master #(
    parameter REFRESH_CLKS = 750,       // 15 us
    parameter TIMEOUT_BCLK = 160,       // 19 us with IOCHRDY held low
    parameter RESET_CLKS   = 50000      // 1 ms of RESET DRV
) (
    input  wire        clk, rst,
    // request: hold req and its operands until done
    input  wire        req, we, io,
    input  wire [23:0] addr,            // addr[0] ignored: be picks the byte
    input  wire [1:0]  be,              // [0] even byte, [1] odd byte
    input  wire [15:0] wdata,           // [7:0] even byte, [15:8] odd byte
    output reg  [15:0] rdata,
    output reg         done,            // one clock
    output reg         timeout,         // valid with done: IOCHRDY never came back
    output reg         was16,           // valid with done: the card answered as 16-bit
    input  wire        dma, input wire [2:0] dma_ch, input wire dma_tc,
    input  wire        refresh_en, reset_cmd,
    output wire        busy_reset,
    // bus pins
    input  wire [15:0] ad_in,
    output reg  [15:0] ad_out,
    output reg         ad_oe,
    output reg         le_hi, le_lo,
    output reg         dbuf_oe_n, dbuf_to_isa,
    output reg         bclk, bale, memr_n, memw_n, smemr_n, smemw_n, ior_n, iow_n, refresh_n,
    output reg         resetdrv,
    output reg         aen, tc, output reg [2:0] dack,   // dack 4 = none, for a 74x138
    input  wire        iochrdy, memcs16_n, iocs16_n
);
    initial begin                                      // safe levels before the first clock
        ad_oe = 0; le_hi = 0; le_lo = 0; dbuf_oe_n = 1; dbuf_to_isa = 0; bclk = 0; bale = 0; memr_n = 1; memw_n = 1; smemr_n = 1; smemw_n = 1;
        ior_n = 1; iow_n = 1; refresh_n = 1; resetdrv = 1; aen = 0; tc = 0; dack = 3'd4;
    end
    // ---- clocks, reset, input synchronisers ----
    reg [2:0] p = 0;                                   // bclk rises as p becomes 0
    always @(posedge clk) begin
        p    <= (p == 5) ? 3'd0 : p + 3'd1;
        bclk <= (p == 5) | (p < 2);
    end
    wire last = (p == 5);

    reg [16:0] rcnt = 0;
    always @(posedge clk)
        if (rst | reset_cmd)            begin rcnt <= 0; resetdrv <= 1; end
        else if (rcnt != RESET_CLKS)    begin rcnt <= rcnt + 1'b1; resetdrv <= 1; end
        else                            resetdrv <= 0;
    assign busy_reset = resetdrv;

    reg [1:0] rdy_s, m16_s, i16_s;
    always @(posedge clk) begin
        rdy_s <= {rdy_s[0], iochrdy};
        m16_s <= {m16_s[0], ~memcs16_n};
        i16_s <= {i16_s[0], ~iocs16_n};
    end

    reg [9:0] rf_cnt; reg rf_pend; reg [7:0] rf_row;

    // ---- sequencer ----
    localparam IDLE = 0, SETUP = 1, ALIGN = 2, TS = 3, TC = 4, HOLD = 5;
    reg [2:0]  st;
    reg [3:0]  n;
    reg        rf, second, wide, cmd, stretched;
    reg [2:0]  t;                                      // BCLKs since TS
    reg [7:0]  tmo;
    wire       dm     = dma & ~rf;
    wire       dwide  = dma_ch[2];
    wire       word   = &be & ~dma;
    wire       a0     = rf ? rf_row[0] : dma ? 1'b0 : (second | ~be[0]);
    wire       sbhe_n = rf | ~be[1];
    wire [2:0] need   = rf ? 3'd3 : dma ? 3'd5 : wide ? 3'd2 : 3'd5;
    wire       below1m = rf | (addr[23:20] == 0);
    // An 8-bit card always listens on the low byte, a 16-bit card takes odd bytes on the high one.
    wire [15:0] wlane = second ? {2{wdata[15:8]}} : word ? wdata : be[1] ? {2{wdata[15:8]}} : {2{wdata[7:0]}};

    always @(posedge clk)
        if (rst) begin
            st <= IDLE; n <= 0; rf <= 0; second <= 0; wide <= 0; cmd <= 0; stretched <= 0; t <= 0; tmo <= 0;
            done <= 0; timeout <= 0; was16 <= 0; rdata <= 0;
            ad_out <= 0; ad_oe <= 0; le_hi <= 0; le_lo <= 0; dbuf_oe_n <= 1; dbuf_to_isa <= 0;
            bale <= 0; memr_n <= 1; memw_n <= 1; smemr_n <= 1; smemw_n <= 1; ior_n <= 1; iow_n <= 1; refresh_n <= 1;
            rf_cnt <= 0; rf_pend <= 0; rf_row <= 0; aen <= 0; tc <= 0; dack <= 3'd4;
        end else begin
            done <= 0;
            if (rf_cnt == REFRESH_CLKS-1) begin rf_cnt <= 0; rf_pend <= refresh_en; end
            else rf_cnt <= rf_cnt + 1'b1;

            // strobes follow cmd
            memr_n  <= ~(cmd & (rf | (~io & ~we & ~dma)));
            smemr_n <= ~(cmd & (rf | (~io & ~we & ~dma)) & below1m);
            memw_n  <= ~(cmd & ~rf & ~io & we & ~dma);
            smemw_n <= ~(cmd & ~rf & ~io & we & ~dma & below1m);
            ior_n   <= ~(cmd & ~rf & (io | dma) & ~we);
            iow_n   <= ~(cmd & ~rf & (io | dma) & we);
            tc      <= dm & dma_tc & (cmd | (st == HOLD && n < 2));   // still there when the strobe ends

            case (st)
            IDLE: begin
                n <= 0; second <= 0; timeout <= 0;
                if (!resetdrv) begin
                    if (rf_pend)           begin rf <= 1; rf_pend <= 0; st <= SETUP; end
                    else if (req & ~done)  begin rf <= 0; st <= SETUP; aen <= dma; if (dma) dack <= dma_ch; end
                end
            end
            SETUP: begin                               // load the two address latches
                n <= n + 1'b1;
                ad_oe <= 1; refresh_n <= ~rf;
                ad_out <= (n < 4) ? {7'h7F, sbhe_n, rf ? 8'h00 : addr[23:16]}
                                  : {rf ? {8'h00, rf_row[7:1]} : addr[15:1], a0};
                le_hi <= ~dm & ((n == 1) | (n == 2));  // DMA leaves the old address: AEN tells cards to ignore it
                le_lo <= ~dm & ((n == 5) | (n == 6));
                if (n == 8) begin st <= ALIGN; n <= 0; end
            end
            ALIGN: begin                               // write data on, then wait for BCLK
                ad_oe <= we & ~rf; ad_out <= dma ? wdata : wlane;
                dbuf_to_isa <= we & ~rf;
                if (we & ~rf) dbuf_oe_n <= 0;
                if (last) st <= TS;
            end
            TS: begin
                bale <= (dm | p >= 2) & ~last;              // second half of TS
                wide <= 0; t <= 0; stretched <= 0; tmo <= 0;
                if (last) begin
                    st <= TC;
                    if (~io & ~rf & ~dma & m16_s[1]) begin wide <= 1; cmd <= 1; if (~we) dbuf_oe_n <= 0; end
                end
            end
            TC: begin
                if (t == 0 && p == 2) begin cmd <= 1; if (~we & ~rf) dbuf_oe_n <= 0; end
                if (last) begin
                    t <= (t == 6) ? t : t + 1'b1;         // stops at 6, so t+1 cannot wrap
                    tmo <= tmo + 1'b1;
                    if (dm) wide <= dwide;
                    else if (t == 0 && io && ~rf && i16_s[1]) wide <= 1;
                    if (t + 1'b1 >= need && t != 0) begin
                        if (!rdy_s[1] && tmo < TIMEOUT_BCLK) stretched <= 1;
                        else if (stretched && rdy_s[1])      stretched <= 0;   // one more BCLK after ready
                        else begin
                            if (!rdy_s[1]) timeout <= 1;
                            cmd <= 0; st <= HOLD; n <= 0;
                            if (~we & ~rf) begin
                                if (dma) rdata <= ad_in;
                                else if (wide) begin
                                    if (be[0]) rdata[7:0]  <= ad_in[7:0];
                                    if (be[1]) rdata[15:8] <= ad_in[15:8];
                                end else if (a0) rdata[15:8] <= ad_in[7:0];
                                else             rdata[7:0]  <= ad_in[7:0];
                            end
                        end
                    end
                end
            end
            HOLD: begin                                // address and data stay 80 ns past the strobe
                n <= n + 1'b1;
                if (~we | rf) dbuf_oe_n <= 1;
                if (n == 5) begin
                    dbuf_oe_n <= 1; ad_oe <= 0; refresh_n <= 1; n <= 0;
                    aen <= 0; dack <= 3'd4;
                    if (rf)                            begin rf_row <= rf_row + 1'b1; st <= IDLE; end
                    else if (word & ~wide & ~second)   begin second <= 1; st <= SETUP; end
                    else                               begin done <= 1; was16 <= wide; st <= IDLE; end
                end
            end
            default: st <= IDLE;
            endcase
        end
endmodule
`default_nettype wire
