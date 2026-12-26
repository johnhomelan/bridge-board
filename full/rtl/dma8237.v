// The AT's two 8237A DMA controllers and the page registers, with the engine that runs transfers.
// Every transfer is one memory access and one ISA cycle, so single, demand and block mode look alike
// except that block mode ignores DRQ once started. Fixed priority, channels 0-3 then 5-7.
// Left out: memory-to-memory, cascade masters, compressed timing, rotating priority.
`default_nettype none
module dma8237 (
    input  wire        clk, rst,
    // registers: sel1 ports 00-0F, sel2 ports C0-DF (a = port >> 1), selp ports 80-8F
    input  wire        sel1, sel2, selp, rd, wr, input wire [3:0] a, input wire [7:0] d, output reg [7:0] q,
    input  wire [7:0]  drq,
    // memory, 16 bits wide, level request held until ack
    output reg         m_req, output reg m_we, output reg [23:0] m_addr, output reg [1:0] m_be, output reg [15:0] m_wd,
    input  wire        m_ack, input wire [15:0] m_rd,
    // ISA side, level request held until ack
    output reg         i_req, output reg i_we, output reg [2:0] i_ch, output reg i_tc, output reg [15:0] i_wd,
    input  wire        i_ack, input wire [15:0] i_rd
);
    reg [15:0] ba [0:7], bc [0:7], ca [0:7], cc [0:7]; reg [7:0] page [0:15]; reg [5:0] mode [0:7];
    reg [7:0] mask, req, tcs; reg [1:0] dis, ff;
    wire sel = sel1 | sel2; wire u = sel2; wire [2:0] ch = {u, a[2:1]};
    function [3:0] pg(input [2:0] c); case (c) 0: pg = 7; 1: pg = 3; 2: pg = 1; 3: pg = 2; 5: pg = 4'hB; 6: pg = 9; 7: pg = 4'hA; default: pg = 4'hF; endcase endfunction

    // ---- pick a channel ----
    wire [7:0] go = ((drq & ~mask) | req) & {{4{~dis[1]}}, {4{~dis[0]}}} & 8'hEF;
    reg [2:0] pick; integer k;
    always @* begin pick = 0; for (k = 7; k >= 0; k = k - 1) if (go[k]) pick = k; end
    reg [2:0] c; reg [2:0] st; reg block;
    localparam IDLE = 0, LOAD = 1, MRD = 2, ISA = 3, MWR = 4, NEXT = 5;
    wire [15:0] cca = ca[c], ccc = cc[c]; wire [5:0] cm = mode[c]; wire last = (ccc == 0); wire w16 = c[2];
    wire [1:0] typ = cm[1:0];                               // 0 verify, 1 device to memory, 2 memory to device
    wire [7:0] cp = page[pg(c)];
    wire odd = m_addr[0];

    always @* begin
        q = 8'hFF;
        if (selp) q = page[a];
        else if (sel) case (a)
            4'd8: q = u ? {req[7:4] | drq[7:4], tcs[7:4]} : {req[3:0] | drq[3:0], tcs[3:0]};
            4'hF: q = {4'hF, u ? mask[7:4] : mask[3:0]};
            4'hD: q = 8'h00;
            default: if (~a[3]) q = a[0] ? (ff[u] ? cc[ch][15:8] : cc[ch][7:0]) : (ff[u] ? ca[ch][15:8] : ca[ch][7:0]);
        endcase
    end
    integer i;
    always @(posedge clk)
        if (rst) begin
            mask <= 8'hFF; req <= 0; tcs <= 0; dis <= 0; ff <= 0; st <= IDLE; m_req <= 0; m_we <= 0; m_addr <= 0; m_be <= 0; m_wd <= 0;
            i_req <= 0; i_we <= 0; i_ch <= 0; i_tc <= 0; i_wd <= 0; c <= 0; block <= 0;
            for (i = 0; i < 16; i = i + 1) page[i] <= 0;
            for (i = 0; i < 8; i = i + 1) begin ba[i] <= 0; bc[i] <= 0; ca[i] <= 0; cc[i] <= 0; mode[i] <= 0; end
        end else begin
            case (st)
            IDLE: if (|go) begin c <= pick; st <= LOAD; end
            LOAD: begin
                m_addr <= w16 ? {cp[7:1], cca, 1'b0} : {cp, cca};
                m_be   <= w16 ? 2'b11 : cca[0] ? 2'b10 : 2'b01;
                i_ch <= c; i_tc <= last; i_we <= (typ == 2);
                block <= (cm[5:4] == 2);
                if (typ == 2) begin m_req <= 1; m_we <= 0; st <= MRD; end
                else begin i_req <= 1; st <= ISA; end
            end
            MRD: if (m_ack) begin m_req <= 0; i_wd <= odd ? {2{m_rd[15:8]}} : m_rd; i_req <= 1; st <= ISA; end
            ISA: if (i_ack) begin
                i_req <= 0;
                if (typ == 1) begin m_wd <= w16 ? i_rd : {2{i_rd[7:0]}}; m_req <= 1; m_we <= 1; st <= MWR; end
                else st <= NEXT;
            end
            MWR: if (m_ack) begin m_req <= 0; st <= NEXT; end
            NEXT: begin
                st <= IDLE;
                ca[c] <= cm[3] ? cca - 1'b1 : cca + 1'b1; cc[c] <= ccc - 1'b1;
                if (last) begin
                    tcs[c] <= 1; req[c] <= 0;
                    if (cm[2]) begin ca[c] <= ba[c]; cc[c] <= bc[c]; end else mask[c] <= 1;
                end else if (block) st <= LOAD;
            end
            default: st <= IDLE;
            endcase
            // ---- register writes ----
            if (wr & selp) page[a] <= d;
            if (wr & sel) case (a)
                4'd8: dis[u] <= d[2];
                4'd9: req[{u, d[1:0]}] <= d[2];
                4'hA: mask[{u, d[1:0]}] <= d[2];
                4'hB: mode[{u, d[1:0]}] <= {d[7:6], d[5], d[4], d[3:2]};
                4'hC: ff[u] <= 0;
                4'hD: begin ff[u] <= 0; dis[u] <= 0; if (u) begin mask[7:4] <= 4'hF; req[7:4] <= 0; tcs[7:4] <= 0; end
                                                       else begin mask[3:0] <= 4'hF; req[3:0] <= 0; tcs[3:0] <= 0; end end
                4'hE: if (u) mask[7:4] <= 0; else mask[3:0] <= 0;
                4'hF: if (u) mask[7:4] <= d[3:0]; else mask[3:0] <= d[3:0];
                default: begin
                    ff[u] <= ~ff[u];
                    if (a[0]) begin if (ff[u]) begin bc[ch][15:8] <= d; cc[ch][15:8] <= d; end else begin bc[ch][7:0] <= d; cc[ch][7:0] <= d; end end
                    else      begin if (ff[u]) begin ba[ch][15:8] <= d; ca[ch][15:8] <= d; end else begin ba[ch][7:0] <= d; ca[ch][7:0] <= d; end end
                end
            endcase
            if (rd & sel) begin
                if (~a[3]) ff[u] <= ~ff[u];
                if (a == 8) begin if (u) tcs[7:4] <= 0; else tcs[3:0] <= 0; end
            end
        end
endmodule
`default_nettype wire
