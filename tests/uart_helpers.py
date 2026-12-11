"""Shared helpers for the UART cocotb tests."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge

CLK_PERIOD_NS = 10  # 100 MHz simulated clock


def clks_per_bit(dut) -> int:
    """Read the CLKS_PER_BIT parameter the DUT was built with."""
    return int(dut.CLKS_PER_BIT.value)


async def start_and_reset(dut, idle_inputs: dict):
    """Start the clock, set idle input values, and hold reset for 5 cycles."""
    cocotb.start_soon(Clock(dut.clk, CLK_PERIOD_NS, unit="ns").start())
    for name, value in idle_inputs.items():
        getattr(dut, name).value = value
    dut.rst.value = 1
    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0
    await RisingEdge(dut.clk)


def frame_bits(byte: int, stop_bit: int = 1) -> list[int]:
    """8N1 frame for one byte: start(0), 8 data bits LSB first, stop."""
    return [0] + [(byte >> i) & 1 for i in range(8)] + [stop_bit]
