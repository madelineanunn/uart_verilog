"""cocotb tests for uart_tx.

Each test acts like a logic analyzer on the `tx` pin: it samples the line in
the middle of every bit period and checks the frame against 8N1.
"""

import random

import cocotb
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

from uart_helpers import clks_per_bit, frame_bits, start_and_reset

TX_IDLE = {"tx_start": 0, "tx_data": 0}


async def send(dut, byte: int):
    """Pulse tx_start for one clock with `byte` on tx_data."""
    dut.tx_data.value = byte
    dut.tx_start.value = 1
    await RisingEdge(dut.clk)
    dut.tx_start.value = 0


async def capture_frame(dut) -> list[int]:
    """Wait for a start bit on tx, then sample 10 bits at their midpoints."""
    cpb = clks_per_bit(dut)
    await FallingEdge(dut.tx)                 # start bit begins
    await ClockCycles(dut.clk, cpb // 2)      # move to the middle of it
    bits = []
    for _ in range(10):
        bits.append(int(dut.tx.value))
        await ClockCycles(dut.clk, cpb)
    return bits


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_idle_line_is_high(dut):
    """After reset, with nothing to send, tx stays high and busy stays low."""
    await start_and_reset(dut, TX_IDLE)
    for _ in range(3 * clks_per_bit(dut)):
        await RisingEdge(dut.clk)
        assert int(dut.tx.value) == 1, "tx must idle high"
        assert int(dut.tx_busy.value) == 0, "tx_busy must be low when idle"


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_single_byte_frame(dut):
    """0xA5 goes out as start, 1,0,1,0,0,1,0,1 (LSB first), stop."""
    await start_and_reset(dut, TX_IDLE)
    capture = cocotb.start_soon(capture_frame(dut))
    await send(dut, 0xA5)
    bits = await capture
    assert bits == frame_bits(0xA5), f"got {bits}, expected {frame_bits(0xA5)}"


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_random_bytes(dut):
    """50 random bytes, each checked bit by bit."""
    await start_and_reset(dut, TX_IDLE)
    rng = random.Random(1234)
    for _ in range(50):
        byte = rng.randrange(256)
        capture = cocotb.start_soon(capture_frame(dut))
        await send(dut, byte)
        bits = await capture
        assert bits == frame_bits(byte), f"byte 0x{byte:02X}: got {bits}"
        while int(dut.tx_busy.value):
            await RisingEdge(dut.clk)


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_busy_and_done_timing(dut):
    """tx_busy covers the whole 10-bit frame; tx_done pulses once at the end."""
    await start_and_reset(dut, TX_IDLE)
    cpb = clks_per_bit(dut)
    await send(dut, 0x3C)
    busy_cycles = 0
    done_pulses = 0
    while True:
        await RisingEdge(dut.clk)
        if int(dut.tx_done.value):
            done_pulses += 1
        if not int(dut.tx_busy.value):
            break
        busy_cycles += 1
    await ClockCycles(dut.clk, 2 * cpb)  # make sure done does not pulse again
    assert done_pulses == 1, f"tx_done pulsed {done_pulses} times"
    # 10 bits * cpb clocks, allow a couple of cycles for handshake latency
    assert abs(busy_cycles - 10 * cpb) <= 2, f"busy for {busy_cycles} cycles"


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_data_latched_on_start(dut):
    """Changing tx_data mid-frame must not corrupt the byte being sent."""
    await start_and_reset(dut, TX_IDLE)
    capture = cocotb.start_soon(capture_frame(dut))
    await send(dut, 0x81)
    dut.tx_data.value = 0x7E          # garbage while the frame is going out
    bits = await capture
    assert bits == frame_bits(0x81), f"got {bits}"


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_back_to_back_bytes(dut):
    """Send the next byte the moment tx_done pulses; every frame must be correct."""
    await start_and_reset(dut, TX_IDLE)
    message = b"APL!"
    captures = []
    for byte in message:
        captures.append(cocotb.start_soon(capture_frame(dut)))
        await send(dut, byte)
        while not int(dut.tx_done.value):   # wait for the stop bit to end
            await RisingEdge(dut.clk)
    for byte, capture in zip(message, captures):
        bits = await capture
        assert bits == frame_bits(byte), f"byte {chr(byte)!r}: got {bits}"
