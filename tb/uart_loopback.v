// uart_loopback.v - test wrapper: the transmitter's output wire feeds the
// receiver's input, so a byte sent by uart_tx should come out of uart_rx.
`timescale 1ns/1ps

module uart_loopback #(
    parameter integer CLKS_PER_BIT = 16
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       tx_start,
    input  wire [7:0] tx_data,
    output wire       tx_busy,
    output wire       tx_done,
    output wire [7:0] rx_data,
    output wire       rx_valid,
    output wire       rx_error
);
    wire line;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst(rst), .tx_start(tx_start), .tx_data(tx_data),
        .tx(line), .tx_busy(tx_busy), .tx_done(tx_done)
    );

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst(rst), .rx(line),
        .rx_data(rx_data), .rx_valid(rx_valid), .rx_error(rx_error)
    );
endmodule
