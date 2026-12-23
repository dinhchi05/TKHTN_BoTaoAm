`timescale 1ns / 1ps
//============================================================================
// buzzer_fifo.v - FIFO dong bo kieu First-Word-Fall-Through (FWFT)
//   rd_data luon la phan tu dau FIFO; rd_en = "da dung xong, bo phan tu nay".
//   Moi phan tu = 1 not nhac: [31:16] tan so (Hz, 0 = lang), [15:0] thoi luong (ms)
//============================================================================
module buzzer_fifo #(
    parameter integer DW = 32,
    parameter integer AW = 6              // do sau = 2^AW (mac dinh 64 not)
)(
    input  wire          clk,
    input  wire          rst,
    input  wire          clr,             // xoa FIFO dong bo
    input  wire          wr_en,
    input  wire [DW-1:0] wr_data,
    input  wire          rd_en,
    output wire [DW-1:0] rd_data,
    output wire          full,
    output wire          empty,
    output reg  [AW:0]   count
);
    reg [DW-1:0] mem [0:(1<<AW)-1];       // Vivado suy ra Distributed RAM
    reg [AW-1:0] wp, rp;

    wire do_wr = wr_en & ~full;
    wire do_rd = rd_en & ~empty;

    always @(posedge clk)
        if (do_wr) mem[wp] <= wr_data;

    assign rd_data = mem[rp];

    always @(posedge clk) begin
        if (rst | clr) begin
            wp <= 0; rp <= 0; count <= 0;
        end else begin
            if (do_wr) wp <= wp + 1'b1;
            if (do_rd) rp <= rp + 1'b1;
            case ({do_wr, do_rd})
                2'b10:   count <= count + 1'b1;
                2'b01:   count <= count - 1'b1;
                default: ;
            endcase
        end
    end

    assign full  = count[AW];             // count == 2^AW
    assign empty = (count == 0);
endmodule
