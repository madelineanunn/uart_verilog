"""End-to-end test: uart_tx output wired straight into uart_rx input.

Passes only when BOTH modules work. This is the system-integration test.
"""

import cocotb
from cocotb.triggers import RisingEdge

from uart_helpers import start_and_reset

IDLE = {"tx_start": 0, "tx_data": 0}


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_every_byte_value(dut):
    """Send all 256 byte values through TX -> RX and check each one."""
    await start_and_reset(dut, IDLE)
    received = []

    async def monitor():
        while True:
            await RisingEdge(dut.clk)
            if int(dut.rx_valid.value):
                received.append(int(dut.rx_data.value))
            assert not int(dut.rx_error.value), "unexpected framing error"

    cocotb.start_soon(monitor())

    for byte in range(256):
        dut.tx_data.value = byte
        dut.tx_start.value = 1
        await RisingEdge(dut.clk)
        dut.tx_start.value = 0
        while not int(dut.tx_done.value):
            await RisingEdge(dut.clk)

    for _ in range(50):  # let the receiver finish the last frame
        await RisingEdge(dut.clk)

    assert received == list(range(256)), (
        f"{len(received)} bytes received; first mismatch at "
        f"{next((i for i, b in enumerate(received) if b != i), len(received))}"
    )
