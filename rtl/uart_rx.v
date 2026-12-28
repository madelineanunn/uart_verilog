// uart_rx.v - UART receiver, 8N1 framing (8 data bits, no parity, 1 stop bit)
//
// Frame on the wire (LSB first), idle line is high:
//
//   idle | start | d0 d1 d2 d3 d4 d5 d6 d7 | stop | idle
//    1   |   0   |        data bits        |  1   |  1
//
// Each bit lasts CLKS_PER_BIT clock cycles (see uart_tx.v). CLKS_PER_BIT must
// be at least 4; 16 or more is recommended for good baud-rate tolerance.
//
// How it works: the falling edge of the start bit starts a counter. Half a bit
// later we are in the middle of the start bit, and every CLKS_PER_BIT clocks
// after that we are in the middle of the next bit, where the line is stable.
//
//   - Good frame: rx_data is updated and rx_valid pulses for one clock.
//   - Stop bit is 0 (framing error): rx_error pulses for one clock, rx_valid
//     does not, and rx_data keeps the last good byte.
//   - Line back high at the middle of the start bit: a glitch, ignored.

`timescale 1ns/1ps

module uart_rx #(
    parameter integer CLKS_PER_BIT = 868
) (
    input  wire       clk,
    input  wire       rst,       // synchronous, active-high reset
    input  wire       rx,        // serial input line (idles high)
    output reg  [7:0] rx_data,   // last byte received
    output reg        rx_valid,  // 1-cycle pulse: rx_data holds a new byte
    output reg        rx_error   // 1-cycle pulse: stop bit was 0
);

    // ---------------- 2-flop synchronizer ----------------
    // rx is asynchronous to clk, so rx_meta may go metastable. rx_sync gives it
    // a full clock to settle; only rx_sync is used below. Both reset to the
    // idle level so that leaving reset does not look like a start bit.
    reg rx_meta, rx_sync;

    always @(posedge clk) begin
        if (rst) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
        end
    end

    // ---------------- state machine ----------------
    localparam [2:0] S_IDLE  = 3'd0,
                     S_START = 3'd1,
                     S_DATA  = 3'd2,
                     S_STOP  = 3'd3,
                     S_WAIT  = 3'd4;   // after a framing error: wait for idle

    // Counter wide enough to count up to CLKS_PER_BIT - 1
    localparam integer CW = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;

    // Clocks from the falling edge to the middle of the start bit
    localparam integer HALF_BIT = (CLKS_PER_BIT - 1) / 2;

    reg [2:0]    state;
    reg [CW-1:0] clk_cnt;   // clocks since the falling edge or the last sample
    reg [2:0]    bit_idx;   // which data bit is sampled next (0..7)
    reg [7:0]    shift;     // data bits received so far

    wire half_done = (clk_cnt == HALF_BIT);
    wire bit_done  = (clk_cnt == CLKS_PER_BIT - 1);

    always @(posedge clk) begin
        if (rst) begin
            state    <= S_IDLE;
            clk_cnt  <= 0;
            bit_idx  <= 0;
            shift    <= 8'd0;
            rx_data  <= 8'd0;
            rx_valid <= 1'b0;
            rx_error <= 1'b0;
        end else begin
            rx_valid <= 1'b0;    // defaults: both are only 1-cycle pulses
            rx_error <= 1'b0;

            case (state)
                S_IDLE: begin
                    clk_cnt <= 0;
                    bit_idx <= 0;
                    if (!rx_sync) begin
                        clk_cnt <= 1;      // this clock is number 0 of the bit
                        state   <= S_START;
                    end
                end

                S_START: begin
                    if (half_done) begin
                        clk_cnt <= 0;
                        state   <= rx_sync ? S_IDLE : S_DATA;  // high = glitch
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_DATA: begin
                    if (bit_done) begin
                        clk_cnt        <= 0;
                        shift[bit_idx] <= rx_sync;   // LSB arrives first
                        bit_idx        <= bit_idx + 1'b1;
                        if (bit_idx == 3'd7)
                            state <= S_STOP;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_STOP: begin
                    if (bit_done) begin
                        clk_cnt <= 0;
                        if (rx_sync) begin
                            // Go idle now, in the middle of the stop bit, to be
                            // ready early if the sender's clock runs fast.
                            rx_data  <= shift;
                            rx_valid <= 1'b1;
                            state    <= S_IDLE;
                        end else begin
                            rx_error <= 1'b1;
                            state    <= S_WAIT;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                // The line is still low here. Going straight to S_IDLE would
                // mistake that low level for a new start bit.
                S_WAIT: begin
                    if (rx_sync)
                        state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
