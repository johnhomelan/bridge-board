// 8254 timer, clocked at 1.193182 MHz by an enable derived from 50 MHz. No BCD counting.
`default_nettype none
module pit_ch (
    input wire clk, rst, tick, gate, input wire wr_ctl, wr_cnt, rd_cnt, latch_cnt, latch_st, input wire [7:0] d,
    output wire [7:0] q, output reg out
);
    reg [2:0] mode; reg [1:0] rw; reg [15:0] reload, cnt, lat; reg [7:0] lo, st_lat;
    reg wphase, rphase, latched, st_latched, loaded, null_c, start, armed, gate_d;
    wire [15:0] cur = latched ? lat : cnt;
    assign q = st_latched ? st_lat : (rw == 2'd1) ? cur[7:0] : (rw == 2'd2) ? cur[15:8] : rphase ? cur[15:8] : cur[7:0];
    wire m2 = (mode[1:0] == 2'd2), m3 = (mode[1:0] == 2'd3);
    always @(posedge clk)
        if (rst) begin
            mode <= 0; rw <= 3; reload <= 0; cnt <= 0; lat <= 0; lo <= 0; st_lat <= 0; wphase <= 0; rphase <= 0;
            latched <= 0; st_latched <= 0; loaded <= 0; null_c <= 1; start <= 0; armed <= 0; out <= 0; gate_d <= 0;
        end else begin
            if (tick) begin
                gate_d <= gate;
                if (start & ~((mode == 1) | (mode == 5))) begin
                    cnt <= reload; start <= 0; null_c <= 0; loaded <= 1; armed <= 1;
                    if (m2 | m3 | mode == 4) out <= 1;
                end else if (gate & ~gate_d & (m2 | m3 | mode == 1 | mode == 5) & (loaded | start)) begin
                    cnt <= reload; start <= 0; null_c <= 0; loaded <= 1; armed <= 1; out <= (mode != 1);
                end else if (loaded) case (1'b1)
                    m2: if (~gate) out <= 1;
                        else if (cnt == 1) begin cnt <= reload; null_c <= 0; out <= 1; end
                        else begin cnt <= cnt - 1'b1; if (cnt == 2) out <= 0; end
                    m3: if (~gate) out <= 1;             // counts by two; an odd count is one tick longer high
                        else if (cnt[15:1] == 1 && ~(cnt[0] & out)) begin cnt <= reload; null_c <= 0; out <= ~out; end
                        else if (cnt == 3) cnt <= 16'd2;
                        else cnt <= {cnt[15:1] - 1'b1, cnt[0]};
                    default: if (gate | mode == 1 | mode == 5) begin
                        cnt <= cnt - 1'b1;
                        if (cnt == 1 && armed) begin armed <= 0; out <= (mode == 4 | mode == 5) ? 1'b0 : 1'b1; end
                        else if (mode == 4 | mode == 5) out <= 1;
                    end
                endcase
            end
            if (wr_ctl) begin
                mode <= (d[2:1] >= 2) ? {1'b0, d[2:1]} : d[3:1]; rw <= d[5:4]; wphase <= 0; rphase <= 0; latched <= 0; st_latched <= 0;
                loaded <= 0; start <= 0; armed <= 0; null_c <= 1; out <= (d[3:1] != 0);
            end
            if (latch_cnt & ~latched) begin lat <= cnt; latched <= 1; end
            if (latch_st & ~st_latched) begin st_lat <= {out, null_c, rw, mode, 1'b0}; st_latched <= 1; end
            if (wr_cnt) begin
                null_c <= 1;
                case (rw)
                    2'd1: begin reload <= {8'h00, d}; start <= ~loaded | ~(m2 | m3); end
                    2'd2: begin reload <= {d, 8'h00}; start <= ~loaded | ~(m2 | m3); end
                    default: if (~wphase) begin lo <= d; wphase <= 1; if (mode == 0) loaded <= 0; end
                             else begin reload <= {d, lo}; wphase <= 0; start <= ~loaded | ~(m2 | m3); end
                endcase
                if (mode == 0) out <= 0;
            end
            if (rd_cnt) begin
                if (st_latched) st_latched <= 0;
                else if (rw == 2'd3) begin rphase <= ~rphase; if (rphase) latched <= 0; end
                else latched <= 0;
            end
        end
endmodule
module pit8254 (
    input wire clk, rst, input wire [1:0] a, input wire rd, wr, input wire [7:0] d, output wire [7:0] q,
    input wire gate2, output wire [2:0] out
);
    reg [25:0] acc; reg tick;                               // 1.193182 MHz out of 50 MHz
    always @(posedge clk)
        if (rst) begin acc <= 0; tick <= 0; end
        else if (acc >= 26'd50000000 - 26'd1193182) begin acc <= acc - (26'd50000000 - 26'd1193182); tick <= 1; end
        else begin acc <= acc + 26'd1193182; tick <= 0; end
    wire ctl = wr & (a == 3), rb = ctl & (d[7:6] == 3), latch = ctl & ~rb & (d[5:4] == 0);
    wire [7:0] qq [0:2];
    genvar i;
    generate for (i = 0; i < 3; i = i + 1) begin : c
        pit_ch u (.clk(clk), .rst(rst), .tick(tick), .gate(i == 2 ? gate2 : 1'b1), .wr_ctl(ctl & ~rb & ~latch & (d[7:6] == i)),
            .wr_cnt(wr & (a == i)), .rd_cnt(rd & (a == i)), .latch_cnt((latch & (d[7:6] == i)) | (rb & ~d[5] & d[i+1])),
            .latch_st(rb & ~d[4] & d[i+1]), .d(d), .q(qq[i]), .out(out[i]));
    end endgenerate
    assign q = (a == 3) ? 8'hFF : qq[a];
endmodule
`default_nettype wire
