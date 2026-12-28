# UART in Verilog with Automated cocotb Tests

A UART transmitter and receiver (8N1, configurable baud) written in Verilog,
checked by an automated cocotb + pytest test suite that runs on every push
through GitHub Actions.

![CI](https://github.com/madelineanunn/uart_verilog/actions/workflows/ci.yml/badge.svg)

## What's here

```
rtl/uart_tx.v           UART transmitter (done)
rtl/uart_rx.v           UART receiver (done)
tb/uart_loopback.v      Test wrapper: TX output wired into RX input
tests/test_uart_tx.py   TX tests: framing, random bytes, busy/done timing, back-to-back frames
tests/test_uart_rx.py   RX tests: random bytes, back-to-back frames, framing error, glitch rejection,
                        baud mismatch, line held low, reset mid-frame
tests/test_loopback.py  End-to-end test: all 256 byte values through TX -> RX
tests/test_runner.py    pytest entry point (builds with Icarus Verilog, runs cocotb)
.github/workflows/ci.yml  Runs the full regression on every push
```

Every design is tested at two baud settings (`CLKS_PER_BIT` = 16 and 17), so
off-by-one errors in the bit counters are caught.

## How a UART frame works

The line idles high. Each byte is sent as 10 bits, least significant bit first:

| start | d0 | d1 | d2 | d3 | d4 | d5 | d6 | d7 | stop |
|-------|----|----|----|----|----|----|----|----|------|
| 0     |    |    |    |    |    |    |    |    | 1    |

Each bit lasts `CLKS_PER_BIT = f_clk / baud` clock cycles. A 100 MHz clock at
115200 baud gives `CLKS_PER_BIT = 868`.

## Run the tests

1. Install Icarus Verilog
   - macOS: `brew install icarus-verilog`
   - Ubuntu/WSL: `sudo apt install iverilog`
   - Windows: easiest is WSL (Ubuntu), then the line above
2. Install the Python packages: `pip install -r requirements.txt`
3. Run everything: `pytest -v tests/test_runner.py`
   - Only the transmitter: `pytest -v tests/test_runner.py -k tx`
   - Only the receiver: `pytest -v tests/test_runner.py -k rx`

### See the waveforms

```
WAVES=1 pytest -v tests/test_runner.py -k tx
```

This writes waveform files into `sim_build/`. Open them in
[GTKWave](https://gtkwave.sourceforge.net/) or [Surfer](https://surfer-project.org/)
to watch `tx`, `tx_busy` and the state machine change bit by bit.

## Status

- [x] Transmitter + tests
- [x] Receiver (2-flop synchronizer, mid-bit sampling, framing-error detection)
- [x] Loopback test passing
- [ ] Run on an FPGA board (echo bytes typed in a serial terminal)
