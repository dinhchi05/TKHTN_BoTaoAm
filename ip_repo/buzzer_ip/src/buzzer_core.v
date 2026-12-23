`timescale 1ns / 1ps
//============================================================================
// buzzer_core.v - Loi buzzer_ip (khong phu thuoc bus)
//   mode = 0 : TONE   - phat lien tuc tan so tone_freq
//   mode = 1 : MELODY - phat cac not trong FIFO
//============================================================================
module buzzer_core #(
    parameter integer CLK_FREQ = 100_000_000,
    parameter integer FIFO_AW  = 6
)(
    input  wire             clk,
    input  wire             rst,
    input  wire             enable,
    input  wire             mode,
    input  wire             pause,
    input  wire [15:0]      tone_freq,
    input  wire [7:0]       duty,
    input  wire [15:0]      gap_ms,
    input  wire             fifo_clr,
    input  wire             fifo_wr,
    input  wire [31:0]      fifo_wdata,
    output wire             pwm_out,
    output wire             pwm_out_n,
    output wire             busy,
    output wire             note_active,
    output wire             fifo_empty,
    output wire             fifo_full,
    output wire [FIFO_AW:0] fifo_count,
    output wire [15:0]      cur_freq,
    output wire             done_pulse
);
    wire [31:0] fifo_rdata;
    wire        fifo_rd;
    wire [15:0] seq_freq;
    wire        seq_on;

    buzzer_fifo #(.DW(32), .AW(FIFO_AW)) u_fifo (
        .clk(clk), .rst(rst), .clr(fifo_clr),
        .wr_en(fifo_wr), .wr_data(fifo_wdata),
        .rd_en(fifo_rd), .rd_data(fifo_rdata),
        .full(fifo_full), .empty(fifo_empty), .count(fifo_count)
    );

    buzzer_sequencer #(.CLK_FREQ(CLK_FREQ)) u_seq (
        .clk(clk), .rst(rst), .run(enable & mode), .pause(pause),
        .fifo_empty(fifo_empty), .fifo_data(fifo_rdata), .fifo_rd(fifo_rd),
        .gap_ms(gap_ms), .note_freq(seq_freq), .note_on(seq_on),
        .busy(busy), .done_pulse(done_pulse)
    );

    wire [15:0] freq_sel = mode ? seq_freq : tone_freq;
    wire        tone_en  = enable & ~pause & (mode ? seq_on : 1'b1);

    buzzer_tone_gen #(.CLK_FREQ(CLK_FREQ)) u_tone (
        .clk(clk), .rst(rst), .en(tone_en), .freq_hz(freq_sel), .duty(duty),
        .pwm_out(pwm_out), .pwm_out_n(pwm_out_n)
    );

    assign note_active = tone_en && (freq_sel != 16'd0) && (duty != 8'd0);
    assign cur_freq    = note_active ? freq_sel : 16'd0;
endmodule
