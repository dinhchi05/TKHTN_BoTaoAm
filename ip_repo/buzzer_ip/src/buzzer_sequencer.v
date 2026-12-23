`timescale 1ns / 1ps
//============================================================================
// buzzer_sequencer.v - Doc not tu FIFO va phat lan luot (giai dieu)
//   Moi not chiem dung "dur" ms: keu (dur - gap) ms, lang gap ms cuoi
//   (gap tao khoang ngat giua 2 not giong nhau, giu dung nhip).
//   FSM: IDLE -> LOAD -> PLAY -> NEXT -> (LOAD | IDLE + done_pulse)
//============================================================================
module buzzer_sequencer #(
    parameter integer CLK_FREQ = 100_000_000
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        run,               // 1 = cho phep phat giai dieu
    input  wire        pause,             // tam dung (giu nguyen vi tri)
    input  wire        fifo_empty,
    input  wire [31:0] fifo_data,
    output reg         fifo_rd,
    input  wire [15:0] gap_ms,
    output reg  [15:0] note_freq,
    output reg         note_on,
    output wire        busy,
    output reg         done_pulse         // 1 xung khi phat het FIFO
);
    localparam integer MS_DIV = CLK_FREQ / 1000;
    localparam integer CW     = (MS_DIV > 1) ? $clog2(MS_DIV) : 1;

    localparam [1:0] S_IDLE = 2'd0, S_LOAD = 2'd1, S_PLAY = 2'd2, S_NEXT = 2'd3;

    reg [1:0]    state;
    reg [15:0]   remain;                  // so ms con lai cua not hien tai
    reg [CW-1:0] ms_cnt;

    wire ms_tick = ~pause && (ms_cnt == MS_DIV-1);
    assign busy  = (state != S_IDLE);

    // Bo chia tao nhip 1 ms, reset o dau moi not -> thoi luong chinh xac
    always @(posedge clk) begin
        if (rst || state != S_PLAY) ms_cnt <= 0;
        else if (!pause)            ms_cnt <= (ms_cnt == MS_DIV-1) ? 0 : ms_cnt + 1'b1;
    end

    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE; fifo_rd <= 1'b0; note_freq <= 16'd0;
            note_on <= 1'b0; remain <= 16'd0; done_pulse <= 1'b0;
        end else begin
            fifo_rd    <= 1'b0;
            done_pulse <= 1'b0;
            if (!run) begin
                state   <= S_IDLE;
                note_on <= 1'b0;
            end else begin
                case (state)
                    S_IDLE: begin
                        note_on <= 1'b0;
                        if (!fifo_empty) state <= S_LOAD;
                    end
                    S_LOAD: begin                   // FIFO FWFT: du lieu da san
                        note_freq <= fifo_data[31:16];
                        remain    <= fifo_data[15:0];
                        fifo_rd   <= 1'b1;
                        state     <= S_PLAY;
                    end
                    S_PLAY: begin
                        if (remain == 16'd0) begin
                            note_on <= 1'b0;
                            state   <= S_NEXT;
                        end else begin
                            note_on <= (note_freq != 16'd0) && (remain > gap_ms);
                            if (ms_tick) remain <= remain - 1'b1;
                        end
                    end
                    S_NEXT: begin
                        note_on <= 1'b0;
                        if (!fifo_empty) state <= S_LOAD;
                        else begin
                            state      <= S_IDLE;
                            done_pulse <= 1'b1;
                        end
                    end
                endcase
            end
        end
    end
endmodule
