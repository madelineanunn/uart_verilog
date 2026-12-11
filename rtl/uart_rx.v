// uart_rx.v - UART receiver, 8N1 framing  *** YOUR TURN ***
//
// Goal: turn the serial line `rx` back into bytes. The port list below is
// fixed because the automated tests in tests/test_uart_rx.py depend on it.
// Fill in the TODOs until `pytest -k rx` passes.
//
// Frame (idle high, LSB first):  start(0) | d0..d7 | stop(1)
// Each bit lasts CLKS_PER_BIT clock cycles.
//
// Required behavior (this is what the tests check):
//   1. When a full, valid frame arrives, put the byte on rx_data and pulse
//      rx_valid high for exactly ONE clock.
//   2. Sample each bit in the MIDDLE of its bit period, not at the edge.
//      Middle of the start bit = (CLKS_PER_BIT-1)/2 clocks after the falling edge.
//   3. If the line is back high at the middle of the start bit, it was a
//      glitch: ignore it and return to idle (no rx_valid).
//   4. If the stop bit is 0 instead of 1, pulse rx_error for one clock and
//      do NOT pulse rx_valid (a "framing error").
//   5. Frames can arrive back to back with no idle time between them.
//
// Hints:
//   - `rx` comes from outside the chip and is not synchronized to clk.
//     Pass it through two flip-flops first (a 2-flop synchronizer) and only
//     use the synchronized version in your state machine.
//   - Look at uart_tx.v for the state-machine style: IDLE, START, DATA, STOP,
//     a clk_cnt counter and a bit_idx counter.
//   - Data arrives LSB first: the first data bit you sample is rx_data[0].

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

    // TODO 1: 2-flop synchronizer for rx

    // TODO 2: state encoding, clk_cnt, bit_idx, shift register

    // TODO 3: the state machine
    always @(posedge clk) begin
        if (rst) begin
            rx_data  <= 8'd0;
            rx_valid <= 1'b0;
            rx_error <= 1'b0;
            // TODO: reset your own registers here
        end else begin
            rx_valid <= 1'b0;
            rx_error <= 1'b0;
            // TODO: IDLE -> START -> DATA -> STOP
        end
    end

endmodule
