// Janus control registers, I/O view offsets 1FF1-1FFF (odd bytes) and 1F9F.
// Behaviour follows WinUAE x86.cpp for board type 2386.
`default_nettype none
module janus_regs (
    input  wire        clk, rst,
    input  wire        rd, wr,        // one-clock strobes, byte access to an odd I/O address
    input  wire [12:0] a,
    input  wire [7:0]  d,
    output reg  [7:0]  q,
    output reg         hit,           // this address is a register, not backing RAM
    input  wire [7:0]  evt,           // one-clock events that set status bits:
                                      // 0 mono RAM  1 colour RAM  2 mono CRTC  3 colour CRTC
                                      // 4 keyboard  5 LPT1  6 COM2  7 SYSINT
    output wire        int2,          // active high: drive /INT2 low
    output reg         pc_reset,      // active high: hold the PC in reset
    output reg  [7:0]  mode,
    output wire        buf_at_a0000,  // shared buffer at A0000, otherwise D0000
    output reg         irq3_req, irq7_req,   // one-clock requests to the PC's PIC
    output reg         kbd_stb,
    output reg  [7:0]  kbd_data,
    output reg         default_mda, speaker_on, drive_to_pc,
    output wire [1:0]  flipper
);
    localparam STATUS = 13'h1FF1, PCSTAT = 13'h1FF3, NEGRST = 13'h1FF5, MODE  = 13'h1FF7,
               MASK   = 13'h1FF9, PCINT  = 13'h1FFB, CTRL   = 13'h1FFD, KBD   = 13'h1FFF,
               CONFIG = 13'h1F9F;

    reg [7:0] status, mask, pcint, ctrl, cfg;

    assign int2         = ~ctrl[0] & |(status & ~mask);
    assign buf_at_a0000 = (mode[6:5] == 2'd1);
    assign flipper      = ctrl[6:5];

    always @* begin
        hit = 1'b1;
        case (a)
            STATUS: q = status;
            PCSTAT: q = 8'hFE;
            NEGRST: q = 8'h00;
            MODE:   q = mode;
            MASK:   q = mask;
            PCINT:  q = pcint;
            CTRL:   q = ctrl;
            KBD:    q = kbd_data;
            CONFIG: q = cfg;
            default: begin q = 8'h00; hit = 1'b0; end
        endcase
    end

    always @(posedge clk)
        if (rst) begin
            status <= 0; mask <= 8'hFF; pcint <= 8'hFF; ctrl <= 8'hFE; mode <= 0; cfg <= 0;
            pc_reset <= 1; irq3_req <= 0; irq7_req <= 0; kbd_stb <= 0; kbd_data <= 0;
            default_mda <= 0; speaker_on <= 1; drive_to_pc <= 0;
        end else begin
            irq3_req <= 0; irq7_req <= 0; kbd_stb <= 0;

            // Reading clears what was read. An event in the same clock survives.
            status <= (rd && a == STATUS) ? evt : (status | evt);

            if (rd && a == NEGRST) pc_reset <= 0;

            if (wr) case (a)
                MODE:  mode <= {1'b0, d[6:0]};       // bit 7 reads 0 on AT boards
                MASK:  mask <= d;
                PCINT: begin
                    pcint    <= d;
                    irq3_req <= ~&d[2:1];
                    irq7_req <= ~d[3];
                end
                CTRL: begin
                    ctrl <= d[0] ? d : (d | 8'h02);
                    if (!d[2]) pc_reset <= 1;        // stays until NEGRST is read
                end
                KBD: begin kbd_data <= d; kbd_stb <= 1; end
                CONFIG: begin
                    cfg <= d;
                    case (d)
                        8'd6,  8'd7:  speaker_on  <= d[0];
                        8'd8,  8'd9:  default_mda <= d[0];
                        8'd10, 8'd11: drive_to_pc <= d[0];
                        default: ;
                    endcase
                end
                default: ;
            endcase
        end
endmodule
`default_nettype wire
