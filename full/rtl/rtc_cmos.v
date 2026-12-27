// MC146818-style clock and 128 bytes of CMOS RAM. No battery yet: it starts at 1 January 2026 and
// the defaults below. The RAM is registers-free, one read port; ports 70/71 are far apart in time.
`default_nettype none
module rtc_cmos (
    input wire [2:0] banks, input wire clk, rst, t32k, input wire [6:0] idx, input wire rd, wr, input wire [7:0] d, output wire [7:0] q, output wire irq
);
    reg [7:0] mem [0:127]; integer i;
    initial begin
        for (i = 0; i < 128; i = i + 1) mem[i] = 0;
        mem[8'h0D] = 8'h80; mem[8'h14] = 8'h21;             // one floppy, 80-column colour
        mem[8'h10] = 8'h40; mem[8'h15] = 8'h80; mem[8'h16] = 8'h02;   // 1.44M; 640K
        mem[8'h32] = 8'h20;
        mem[8'h3D] = 8'h21;                                 // boot order of the Bochs BIOS: floppy, then hard disk
    end
    reg [7:0] mq; always @(posedge clk) begin if (wr & (idx >= 14)) mem[idx] <= d; mq <= mem[idx]; end
    // Like the real part, the time is kept in whatever form register B asks for (BCD or binary).
    reg [7:0] sec, min, hour, dow, day, mon, year, asec, amin, ahour, ra, rb; reg pf, af, uf;
    wire bin = rb[2], h24 = rb[1];
    function [7:0] inc(input [7:0] v); inc = (~bin & (v[3:0] == 9)) ? {v[7:4] + 4'd1, 4'd0} : v + 8'd1; endfunction
    function is(input [7:0] v, input [7:0] b, input [7:0] c); is = (v == (bin ? b : c)); endfunction     // v equals b in binary, c in BCD
    wire leap = bin ? (year[1:0] == 0) : ({year[4] ^ year[1], year[0]} == 0);
    wire m30  = is(mon, 4, 8'h04) | is(mon, 6, 8'h06) | is(mon, 9, 8'h09) | is(mon, 11, 8'h11), feb = (mon == 2);
    wire eom  = feb ? (leap ? is(day, 29, 8'h29) : is(day, 28, 8'h28)) : m30 ? is(day, 30, 8'h30) : is(day, 31, 8'h31);
    wire h_last = h24 ? is(hour, 23, 8'h23) : (hour[7] & is({1'b0, hour[6:0]}, 11, 8'h11));
    wire [7:0] h_next = h24 ? (h_last ? 8'd0 : inc(hour)) :
                        is({1'b0, hour[6:0]}, 11, 8'h11) ? {~hour[7], bin ? 7'd12 : 7'h12} :
                        is({1'b0, hour[6:0]}, 12, 8'h12) ? {hour[7], 7'd1} : inc(hour);
    reg [14:0] pre; wire tick = t32k & (&pre); wire uip = (&pre[14:3]) & ~rb[7]; reg tick_d;   // UIP 244 us ahead
    reg [14:0] pdiv, pdiv_d;                                // 32.768 kHz divider for the periodic interrupt
    wire [3:0] rs = (ra[3:0] == 1 || ra[3:0] == 2) ? ra[3:0] + 4'd7 : ra[3:0];
    wire pbit = (rs == 0) ? 1'b0 : pdiv[rs - 2], pbit_d = (rs == 0) ? 1'b0 : pdiv_d[rs - 2];
    assign irq = (pf & rb[6]) | (af & rb[5]) | (uf & rb[4]);
    reg [7:0] t;
    always @* case (idx)
        0: t = sec; 1: t = asec; 2: t = min; 3: t = amin; 4: t = hour; 5: t = ahour; 6: t = dow; 7: t = day; 8: t = mon; 9: t = year;
        10: t = {uip, ra[6:0]}; 11: t = rb; 12: t = {irq, pf, af, uf, 4'd0}; 13: t = 8'h80; default: t = 8'h00;
    endcase
    reg [7:0] tq; always @(posedge clk) tq <= t;
    // memory size, from the power-up count: 17/18 and 30/31 KB above 1 MB, 34/35 64 KB blocks above 16 MB
    reg [7:0] sz; always @(posedge clk) case (idx) 7'h18, 7'h31: sz <= {banks, 5'd0} - 8'd4; 7'h34: sz <= (banks == 3) ? 8'h80 : 8'h00; 7'h35: sz <= (banks == 4) ? 8'h01 : 8'h00; default: sz <= 8'h00; endcase
    wire is_sz = (idx == 7'h17) | (idx == 7'h18) | (idx == 7'h30) | (idx == 7'h31) | (idx == 7'h34) | (idx == 7'h35);
    assign q = (idx < 14) ? tq : is_sz ? sz : mq;
    always @(posedge clk)
        if (rst) begin
            // the clock itself keeps running through a PC reset; only interrupt enables clear
            rb <= rb & 8'h87; pf <= 0; af <= 0; uf <= 0; pdiv_d <= pdiv;
        end else begin
            pdiv_d <= pdiv; if (t32k) pdiv <= pdiv + 1'b1; tick_d <= tick;
            if (rd && idx == 12) begin pf <= 0; af <= 0; uf <= 0; end
            if (pbit & ~pbit_d) pf <= 1;
            if (t32k) pre <= pre + 1'b1;
            if (tick & ~rb[7]) begin
                uf <= 1;
                if (~is(sec, 59, 8'h59)) sec <= inc(sec);
                else begin sec <= 0; if (~is(min, 59, 8'h59)) min <= inc(min);
                else begin min <= 0; hour <= h_next; if (h_last) begin
                    dow <= (dow == 7) ? 8'd1 : dow + 1'b1; if (~eom) day <= inc(day);
                else begin day <= 1; if (~is(mon, 12, 8'h12)) mon <= inc(mon); else begin mon <= 1; year <= is(year, 99, 8'h99) ? 8'd0 : inc(year); end end end end end
            end
            if (tick_d && (&asec[7:6] || sec == asec) && (&amin[7:6] || min == amin) && (&ahour[7:6] || hour == ahour)) af <= 1;
            if (wr) case (idx)
                0: sec <= d; 1: asec <= d; 2: min <= d; 3: amin <= d; 4: hour <= d; 5: ahour <= d; 6: dow <= d; 7: day <= d; 8: mon <= d; 9: year <= d;
                10: ra <= d; 11: rb <= d; default: ;
            endcase
        end
    initial begin sec = 0; min = 0; hour = 0; day = 1; mon = 1; year = 8'h26; dow = 5; ra = 8'h26; rb = 8'h02; pre = 0; tick_d = 0; pdiv = 0; pdiv_d = 0;
        asec = 0; amin = 0; ahour = 0; pf = 0; af = 0; uf = 0; end
endmodule
`default_nettype wire
