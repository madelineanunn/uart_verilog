"""cocotb tests for uart_rx.

The test drives the `rx` pin bit by bit, like an external device sending
serial data, then checks what the receiver reports.
"""

import random

import cocotb
from cocotb.triggers import ClockCycles, RisingEdge, Timer

from uart_helpers import CLK_PERIOD_NS, clks_per_bit, frame_bits, start_and_reset

RX_IDLE = {"rx": 1}


async def drive_bits(dut, bits: list[int]):
    """Hold each bit on rx for exactly CLKS_PER_BIT clocks."""
    cpb = clks_per_bit(dut)
    for b in bits:
        dut.rx.value = b
        await ClockCycles(dut.clk, cpb)


class Monitor:
    """Records every rx_valid and rx_error pulse in the background."""

    def __init__(self, dut):
        self.dut = dut
        self.bytes: list[int] = []
        self.errors = 0
        cocotb.start_soon(self._run())

    async def _run(self):
        while True:
            await RisingEdge(self.dut.clk)
            if int(self.dut.rx_valid.value):
                self.bytes.append(int(self.dut.rx_data.value))
            if int(self.dut.rx_error.value):
                self.errors += 1


async def settle(dut, bits: int = 3):
    """Idle the line for a few bit periods so the last frame finishes."""
    dut.rx.value = 1
    await ClockCycles(dut.clk, bits * clks_per_bit(dut))


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_single_byte(dut):
    """One frame of 0xA5 produces exactly one rx_valid with rx_data = 0xA5."""
    await start_and_reset(dut, RX_IDLE)
    mon = Monitor(dut)
    await drive_bits(dut, frame_bits(0xA5))
    await settle(dut)
    assert mon.bytes == [0xA5], f"received {[hex(b) for b in mon.bytes]}"
    assert mon.errors == 0


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_random_bytes(dut):
    """100 random bytes with random idle gaps between them."""
    await start_and_reset(dut, RX_IDLE)
    mon = Monitor(dut)
    rng = random.Random(42)
    sent = [rng.randrange(256) for _ in range(100)]
    for byte in sent:
        await drive_bits(dut, frame_bits(byte))
        await ClockCycles(dut.clk, rng.randrange(0, 3 * clks_per_bit(dut)))
    await settle(dut)
    assert mon.bytes == sent, "received bytes do not match sent bytes"
    assert mon.errors == 0


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_back_to_back_frames(dut):
    """Frames with zero idle time between them (stop bit -> next start bit)."""
    await start_and_reset(dut, RX_IDLE)
    mon = Monitor(dut)
    message = list(b"Hello, APL")
    bits = [b for byte in message for b in frame_bits(byte)]
    await drive_bits(dut, bits)
    await settle(dut)
    assert bytes(mon.bytes) == bytes(message), f"received {bytes(mon.bytes)!r}"


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_framing_error(dut):
    """A stop bit of 0 must raise rx_error and must NOT raise rx_valid."""
    await start_and_reset(dut, RX_IDLE)
    mon = Monitor(dut)
    await drive_bits(dut, frame_bits(0x55, stop_bit=0))
    await settle(dut)
    assert mon.errors == 1, f"rx_error pulsed {mon.errors} times"
    assert mon.bytes == [], "a frame with a bad stop bit must not be reported"
    # The receiver must recover and take the next good frame.
    await drive_bits(dut, frame_bits(0x3C))
    await settle(dut)
    assert mon.bytes == [0x3C], f"after the error, received {mon.bytes}"


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_start_bit_glitch_ignored(dut):
    """A low pulse shorter than half a bit is noise, not a start bit."""
    await start_and_reset(dut, RX_IDLE)
    mon = Monitor(dut)
    cpb = clks_per_bit(dut)
    dut.rx.value = 0
    await ClockCycles(dut.clk, max(1, cpb // 4))
    await settle(dut)
    assert mon.bytes == [] and mon.errors == 0, "glitch was treated as a frame"
    await drive_bits(dut, frame_bits(0xF0))
    await settle(dut)
    assert mon.bytes == [0xF0]


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_valid_is_one_cycle(dut):
    """rx_valid must be high for exactly one clock per byte."""
    await start_and_reset(dut, RX_IDLE)
    high_cycles = 0

    async def count():
        nonlocal high_cycles
        while True:
            await RisingEdge(dut.clk)
            high_cycles += int(dut.rx_valid.value)

    cocotb.start_soon(count())
    await drive_bits(dut, frame_bits(0x99))
    await settle(dut)
    assert high_cycles == 1, f"rx_valid was high for {high_cycles} cycles"


@cocotb.test(timeout_time=5, timeout_unit="ms")
@cocotb.parametrize(percent=[-3, 3])
async def test_baud_mismatch(dut, percent):
    """A sender whose bits are 3% short or long is still received correctly."""
    await start_and_reset(dut, RX_IDLE)
    mon = Monitor(dut)
    bit_ps = clks_per_bit(dut) * CLK_PERIOD_NS * 10 * (100 + percent)
    message = [0x00, 0xFF, 0x55, 0xAA, 0x80, 0x01]
    for byte in message:
        for b in frame_bits(byte):
            dut.rx.value = b
            await Timer(bit_ps, unit="ps")
    await settle(dut)
    assert mon.bytes == message, f"received {[hex(b) for b in mon.bytes]}"
    assert mon.errors == 0


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_line_held_low(dut):
    """A line stuck low (a "break") is one error, not a stream of frames."""
    await start_and_reset(dut, RX_IDLE)
    mon = Monitor(dut)
    await drive_bits(dut, [0] * 35)
    await settle(dut)
    assert mon.errors == 1, f"rx_error pulsed {mon.errors} times"
    assert mon.bytes == []
    await drive_bits(dut, frame_bits(0xC3))
    await settle(dut)
    assert mon.bytes == [0xC3], f"after the break, received {mon.bytes}"


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_reset_mid_frame(dut):
    """Reset during a frame drops it; the next frame is received normally."""
    await start_and_reset(dut, RX_IDLE)
    mon = Monitor(dut)
    await drive_bits(dut, frame_bits(0x5A)[:5])
    dut.rx.value = 1
    dut.rst.value = 1
    await ClockCycles(dut.clk, 3)
    dut.rst.value = 0
    await settle(dut, bits=12)
    assert mon.bytes == [] and mon.errors == 0, "the aborted frame was reported"
    await drive_bits(dut, frame_bits(0x5A))
    await settle(dut)
    assert mon.bytes == [0x5A]
