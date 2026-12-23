`timescale 1ns / 1ps
//============================================================================
// buzzer_tone_gen.v - Bo tao song vuong theo tan so cau hinh (DDS)
//   Thanh tich luy pha 32 bit: acc += inc moi chu ky clock
//   inc = f * 2^32 / CLK_FREQ  (tinh bang nhan hang so: (f * K) >> 16, K = 2^48/CLK_FREQ)
//   => sai so tan so < 0.03 Hz, khong can bo chia.
//   Duty (am luong): pwm = (acc[31:24] < duty); duty = 128 -> 50% (song vuong chuan)
//============================================================================
module buzzer_tone_gen #(
    parameter integer CLK_FREQ = 100_000_000
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,
    input  wire [15:0] freq_hz,           // 0 = lang
    input  wire [7:0]  duty,              // 0..255, 128 = 50%
    output reg         pwm_out,
    output reg         pwm_out_n          // nguoc pha (de lai coi vi sai), = 0 khi im lang
);
    localparam [63:0] K = ((64'd1 << 48) + CLK_FREQ/2) / CLK_FREQ;

    reg  [31:0] inc;
    reg  [31:0] acc;
    wire [63:0] prod   = {48'd0, freq_hz} * K;
    wire        active = en && (freq_hz != 16'd0) && (duty != 8'd0);
    wire        level  = (acc[31:24] < duty);

    always @(posedge clk) begin
        if (rst) begin
            inc <= 32'd0; acc <= 32'd0; pwm_out <= 1'b0; pwm_out_n <= 1'b0;
        end else begin
            inc <= prod[47:16];           // thanh ghi hoa (pipeline phep nhan)
            if (!active) begin
                acc <= 32'd0; pwm_out <= 1'b0; pwm_out_n <= 1'b0;
            end else begin
                acc       <= acc + inc;
                pwm_out   <=  level;
                pwm_out_n <= ~level;
            end
        end
    end
endmodule
