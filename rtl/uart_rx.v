// uart_rx.v - UART receiver, 8N1 framing (8 data bits, no parity, 1 stop bit)
//
// Turns the serial line `rx` back into bytes.
//
// Frame (idle high, LSB first):  start(0) | d0..d7 | stop(1)
// Each bit lasts CLKS_PER_BIT clock cycles.
//
// Behavior (checked by tests/test_uart_rx.py):
//   1. When a full, valid frame arrives, rx_data holds the byte and rx_valid
//      pulses high for exactly one clock.
//   2. Each bit is sampled near the MIDDLE of its bit period, not at the edge.
//   3. If the line is back high at the middle of the start bit, it was a
//      glitch: ignore it and return to idle (no rx_valid).
//   4. If the stop bit is 0 instead of 1, rx_error pulses for one clock and
//      rx_valid does not (a "framing error").
//   5. Frames can arrive back to back with no idle time between them.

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

    // 2-flop synchronizer for rx: use rx_sync from here on, never rx directly
    reg rx_meta, rx_sync;

    // rx_sync one clock ago. Was 1 and is now 0 = the line just fell.
    reg  rx_prev;
    wire falling_edge = rx_prev && !rx_sync;

    // ---------------- state machine ----------------
    localparam [1:0] S_IDLE  = 2'd0,   // waiting for a start bit
                     S_START = 2'd1,   // checking the start bit is real
                     S_DATA  = 2'd2,   // collecting the 8 data bits
                     S_STOP  = 2'd3;   // checking the stop bit

    // Counter wide enough to count up to CLKS_PER_BIT - 1
    localparam integer CW = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;

    reg [1:0]    state;
    reg [CW-1:0] clk_cnt;   // clocks since the last sample (or falling edge)
    reg [2:0]    bit_idx;   // which data bit comes next (0..7)
    reg [7:0]    shift;     // the byte being built up

    wire half_bit = (clk_cnt == (CLKS_PER_BIT - 1) / 2);
    wire full_bit = (clk_cnt == CLKS_PER_BIT - 1);

    always @(posedge clk) begin
        if (rst) begin
            rx_data  <= 8'd0;
            rx_valid <= 1'b0;
            rx_error <= 1'b0;
            rx_meta  <= 1'b1;  // the line idles high, so reset to 1
            rx_sync  <= 1'b1;
            rx_prev  <= 1'b1;
            state    <= S_IDLE;
            clk_cnt  <= 0;
            bit_idx  <= 0;
            shift    <= 8'd0;
        end else begin
            rx_valid <= 1'b0;  // default: these are only 1-cycle pulses
            rx_error <= 1'b0;
            rx_meta  <= rx;
            rx_sync  <= rx_meta;
            rx_prev  <= rx_sync;

            case (state)
                // Wait for the line to FALL, not just to be low. After a bad
                // stop bit the line may still be low, and that is not a new
                // start bit.
                S_IDLE: begin
                    clk_cnt <= 0;
                    bit_idx <= 0;
                    if (falling_edge)
                        state <= S_START;
                end

                // Half a bit later we are in the middle of the start bit.
                S_START: begin
                    if (half_bit) begin
                        clk_cnt <= 0;
                        state   <= rx_sync ? S_IDLE    // back high: a glitch
                                           : S_DATA;   // still low: real
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                // From the middle of one bit, a full bit period later is the
                // middle of the next one.
                S_DATA: begin
                    if (full_bit) begin
                        clk_cnt        <= 0;
                        shift[bit_idx] <= rx_sync;     // LSB arrives first
                        if (bit_idx == 3'd7)
                            state <= S_STOP;
                        else
                            bit_idx <= bit_idx + 1'b1;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                // Go back to idle from the MIDDLE of the stop bit, so we are
                // already waiting if the next frame follows immediately.
                S_STOP: begin
                    if (full_bit) begin
                        clk_cnt <= 0;
                        state   <= S_IDLE;
                        if (rx_sync) begin
                            rx_data  <= shift;
                            rx_valid <= 1'b1;
                        end else begin
                            rx_error <= 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
