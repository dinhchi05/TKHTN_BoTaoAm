`timescale 1ns / 1ps
//============================================================================
// buzzer_ip.v - IP AXI4-Lite (dung voi MicroBlaze), dong goi bang IP Packager
//
// Ban do thanh ghi (offset tu base address):
//  0x00 CTRL      RW  [0] EN  [1] MODE (0=tone,1=melody)  [2] PAUSE  [3] IRQ_EN
//                     [4] FIFO_CLR (ghi 1 = xoa FIFO, tu ve 0)
//  0x04 STATUS    R   [0] BUSY [1] FIFO_EMPTY [2] FIFO_FULL [3] DONE (W1C)
//                     [4] NOTE_ACTIVE [15:8] FIFO_COUNT
//  0x08 TONE_FREQ RW  [15:0] tan so che do TONE (Hz)
//  0x0C DUTY      RW  [7:0]  do rong xung / am luong (128 = 50%)
//  0x10 NOTE_FIFO W   [31:16] tan so Hz (0 = lang), [15:0] thoi luong ms
//  0x14 GAP_MS    RW  [15:0] khoang lang cuoi moi not (ms)
//  0x18 CUR_FREQ  R   [15:0] tan so dang phat (0 = im)
//  0x1C ID        R   0x425A0100 ("BZ" v1.00)
//  irq = IRQ_EN & DONE (muc cao, noi vao AXI INTC)
//============================================================================
module buzzer_ip #(
    parameter integer CLK_FREQ             = 100_000_000,  // tan so s00_axi_aclk
    parameter integer FIFO_AW              = 6,            // FIFO 64 not (toi da 7)
    parameter integer C_S00_AXI_DATA_WIDTH = 32,
    parameter integer C_S00_AXI_ADDR_WIDTH = 5
)(
    output wire buzzer_out,
    output wire buzzer_out_n,
    output wire irq,

    input  wire                                s00_axi_aclk,
    input  wire                                s00_axi_aresetn,
    input  wire [C_S00_AXI_ADDR_WIDTH-1:0]     s00_axi_awaddr,
    input  wire [2:0]                          s00_axi_awprot,
    input  wire                                s00_axi_awvalid,
    output wire                                s00_axi_awready,
    input  wire [C_S00_AXI_DATA_WIDTH-1:0]     s00_axi_wdata,
    input  wire [(C_S00_AXI_DATA_WIDTH/8)-1:0] s00_axi_wstrb,
    input  wire                                s00_axi_wvalid,
    output wire                                s00_axi_wready,
    output wire [1:0]                          s00_axi_bresp,
    output reg                                 s00_axi_bvalid,
    input  wire                                s00_axi_bready,
    input  wire [C_S00_AXI_ADDR_WIDTH-1:0]     s00_axi_araddr,
    input  wire [2:0]                          s00_axi_arprot,
    input  wire                                s00_axi_arvalid,
    output wire                                s00_axi_arready,
    output reg  [C_S00_AXI_DATA_WIDTH-1:0]     s00_axi_rdata,
    output wire [1:0]                          s00_axi_rresp,
    output reg                                 s00_axi_rvalid,
    input  wire                                s00_axi_rready
);
    localparam [31:0] IP_ID = 32'h425A_0100;

    wire clk = s00_axi_aclk;
    wire rst = ~s00_axi_aresetn;

    // ---------------- Thanh ghi ----------------
    reg        ctrl_en, ctrl_mode, ctrl_pause, ctrl_irq_en;
    reg [15:0] tone_freq, gap_ms;
    reg [7:0]  duty;
    reg        fifo_clr_p, fifo_wr_p;
    reg [31:0] fifo_wdata;
    reg        done_flag;

    // ---------------- Tin hieu loi ----------------
    (* mark_debug = "true" *) wire             core_busy;
    (* mark_debug = "true" *) wire             core_active;
    (* mark_debug = "true" *) wire             core_empty;
    (* mark_debug = "true" *) wire             core_full;
    (* mark_debug = "true" *) wire             core_done;
    (* mark_debug = "true" *) wire [FIFO_AW:0] core_count;
    (* mark_debug = "true" *) wire [15:0]      core_freq;

    // ---------------- Kenh ghi AXI (AW va W doc lap) ----------------
    reg                            aw_ok, w_ok;
    reg [C_S00_AXI_ADDR_WIDTH-1:0] aw_addr_q;
    reg [31:0]                     w_data_q;
    reg [3:0]                      w_strb_q;

    wire [31:0] wmask    = {{8{w_strb_q[3]}}, {8{w_strb_q[2]}}, {8{w_strb_q[1]}}, {8{w_strb_q[0]}}};
    wire [31:0] ctrl_cur = {28'd0, ctrl_irq_en, ctrl_pause, ctrl_mode, ctrl_en};
    wire [31:0] ctrl_new = (ctrl_cur & ~wmask) | (w_data_q & wmask);

    assign s00_axi_awready = ~aw_ok & ~s00_axi_bvalid;
    assign s00_axi_wready  = ~w_ok  & ~s00_axi_bvalid;
    assign s00_axi_bresp   = 2'b00;   // OKAY
    assign s00_axi_rresp   = 2'b00;

    always @(posedge clk) begin
        if (rst) begin
            aw_ok <= 1'b0; w_ok <= 1'b0; aw_addr_q <= 0; w_data_q <= 0; w_strb_q <= 0;
            s00_axi_bvalid <= 1'b0;
            ctrl_en <= 1'b0; ctrl_mode <= 1'b0; ctrl_pause <= 1'b0; ctrl_irq_en <= 1'b0;
            tone_freq <= 16'd1000; duty <= 8'd128; gap_ms <= 16'd20;
            fifo_clr_p <= 1'b0; fifo_wr_p <= 1'b0; fifo_wdata <= 32'd0; done_flag <= 1'b0;
        end else begin
            fifo_clr_p <= 1'b0;
            fifo_wr_p  <= 1'b0;

            if (s00_axi_bvalid && s00_axi_bready) s00_axi_bvalid <= 1'b0;

            if (s00_axi_awvalid && s00_axi_awready) begin
                aw_ok <= 1'b1; aw_addr_q <= s00_axi_awaddr;
            end
            if (s00_axi_wvalid && s00_axi_wready) begin
                w_ok <= 1'b1; w_data_q <= s00_axi_wdata; w_strb_q <= s00_axi_wstrb;
            end

            if (aw_ok && w_ok) begin
                aw_ok <= 1'b0; w_ok <= 1'b0;
                s00_axi_bvalid <= 1'b1;
                case (aw_addr_q[4:2])
                    3'd0: begin
                        ctrl_en     <= ctrl_new[0];
                        ctrl_mode   <= ctrl_new[1];
                        ctrl_pause  <= ctrl_new[2];
                        ctrl_irq_en <= ctrl_new[3];
                        fifo_clr_p  <= w_strb_q[0] & w_data_q[4];
                    end
                    3'd1: if (w_strb_q[0] & w_data_q[3]) done_flag <= 1'b0;   // W1C
                    3'd2: tone_freq <= (tone_freq & ~wmask[15:0]) | (w_data_q[15:0] & wmask[15:0]);
                    3'd3: duty      <= (duty      & ~wmask[7:0])  | (w_data_q[7:0]  & wmask[7:0]);
                    3'd4: begin fifo_wr_p <= 1'b1; fifo_wdata <= w_data_q; end
                    3'd5: gap_ms    <= (gap_ms    & ~wmask[15:0]) | (w_data_q[15:0] & wmask[15:0]);
                    default: ;
                endcase
            end

            if (core_done) done_flag <= 1'b1;   // dat sau W1C -> khong mat su kien
        end
    end

    // ---------------- Kenh doc AXI ----------------
    wire [7:0]  cnt8     = core_count;
    wire [31:0] status_w = {16'd0, cnt8, 3'd0, core_active, done_flag, core_full, core_empty, core_busy};

    assign s00_axi_arready = ~s00_axi_rvalid;

    always @(posedge clk) begin
        if (rst) begin
            s00_axi_rvalid <= 1'b0; s00_axi_rdata <= 0;
        end else if (s00_axi_arvalid && s00_axi_arready) begin
            s00_axi_rvalid <= 1'b1;
            case (s00_axi_araddr[4:2])
                3'd0: s00_axi_rdata <= ctrl_cur;
                3'd1: s00_axi_rdata <= status_w;
                3'd2: s00_axi_rdata <= {16'd0, tone_freq};
                3'd3: s00_axi_rdata <= {24'd0, duty};
                3'd4: s00_axi_rdata <= 32'd0;          // NOTE_FIFO chi ghi
                3'd5: s00_axi_rdata <= {16'd0, gap_ms};
                3'd6: s00_axi_rdata <= {16'd0, core_freq};
                3'd7: s00_axi_rdata <= IP_ID;
            endcase
        end else if (s00_axi_rvalid && s00_axi_rready) begin
            s00_axi_rvalid <= 1'b0;
        end
    end

    assign irq = ctrl_irq_en & done_flag;

    buzzer_core #(.CLK_FREQ(CLK_FREQ), .FIFO_AW(FIFO_AW)) u_core (
        .clk(clk), .rst(rst),
        .enable(ctrl_en), .mode(ctrl_mode), .pause(ctrl_pause),
        .tone_freq(tone_freq), .duty(duty), .gap_ms(gap_ms),
        .fifo_clr(fifo_clr_p), .fifo_wr(fifo_wr_p), .fifo_wdata(fifo_wdata),
        .pwm_out(buzzer_out), .pwm_out_n(buzzer_out_n),
        .busy(core_busy), .note_active(core_active),
        .fifo_empty(core_empty), .fifo_full(core_full), .fifo_count(core_count),
        .cur_freq(core_freq), .done_pulse(core_done)
    );
endmodule
