// uart_tx.v - UART transmitter, 8N1 framing (8 data bits, no parity, 1 stop bit)
//
// Frame on the wire (LSB first), idle line is high:
//
//   idle | start | d0 d1 d2 d3 d4 d5 d6 d7 | stop | idle
//    1   |   0   |        data bits        |  1   |  1
//
// Each bit is held for CLKS_PER_BIT clock cycles.
//   CLKS_PER_BIT = f_clk / baud_rate
//   e.g. 100 MHz clock, 115200 baud -> 100e6 / 115200 = 868 (rounded)
//
// Usage: put a byte on tx_data and pulse tx_start high for one clock while
// tx_busy is low. tx_done pulses high for one clock when the stop bit ends.

`timescale 1ns/1ps

module uart_tx #(
    parameter integer CLKS_PER_BIT = 868
) (
    input  wire       clk,
    input  wire       rst,       // synchronous, active-high reset
    input  wire       tx_start,  // 1-cycle pulse: begin sending tx_data
    input  wire [7:0] tx_data,   // byte to send (latched on tx_start)
    output reg        tx,        // serial output line
    output wire       tx_busy,   // high while a frame is being sent
    output reg        tx_done    // 1-cycle pulse when the frame finishes
);

    // ---------------- state machine ----------------
    localparam [1:0] S_IDLE  = 2'd0,
                     S_START = 2'd1,
                     S_DATA  = 2'd2,
                     S_STOP  = 2'd3;

    // Counter wide enough to count up to CLKS_PER_BIT - 1
    localparam integer CW = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;

    reg [1:0]    state;
    reg [CW-1:0] clk_cnt;   // clocks spent on the current bit
    reg [2:0]    bit_idx;   // which data bit is on the line (0..7)
    reg [7:0]    shift;     // copy of the byte being sent

    wire bit_done = (clk_cnt == CLKS_PER_BIT - 1);

    assign tx_busy = (state != S_IDLE);

    always @(posedge clk) begin
        if (rst) begin
            state   <= S_IDLE;
            tx      <= 1'b1;     // UART line idles high
            tx_done <= 1'b0;
            clk_cnt <= 0;
            bit_idx <= 0;
            shift   <= 8'd0;
        end else begin
            tx_done <= 1'b0;     // default: done is only a 1-cycle pulse

            case (state)
                S_IDLE: begin
                    tx      <= 1'b1;
                    clk_cnt <= 0;
                    bit_idx <= 0;
                    if (tx_start) begin
                        shift <= tx_data;   // latch so tx_data may change
                        tx    <= 1'b0;      // start bit
                        state <= S_START;
                    end
                end

                S_START: begin
                    if (bit_done) begin
                        clk_cnt <= 0;
                        tx      <= shift[0];   // first data bit (LSB)
                        state   <= S_DATA;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_DATA: begin
                    if (bit_done) begin
                        clk_cnt <= 0;
                        if (bit_idx == 3'd7) begin
                            tx    <= 1'b1;     // stop bit
                            state <= S_STOP;
                        end else begin
                            bit_idx <= bit_idx + 1'b1;
                            tx      <= shift[bit_idx + 1'b1];
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_STOP: begin
                    if (bit_done) begin
                        clk_cnt <= 0;
                        tx_done <= 1'b1;
                        state   <= S_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
