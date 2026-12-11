"""pytest entry point: builds each Verilog design with Icarus Verilog and
runs its cocotb tests. Run everything with:  pytest -v

Each design is tested at two baud settings (CLKS_PER_BIT = 16 and an odd 17)
so off-by-one mistakes in the bit counters get caught.
"""

import os
from pathlib import Path

import pytest
from cocotb_tools.runner import get_runner

ROOT = Path(__file__).resolve().parent.parent
RTL = Path(os.environ.get("UART_RTL_DIR", ROOT / "rtl"))
TB = ROOT / "tb"
TESTS = Path(__file__).resolve().parent
SIM = os.environ.get("SIM", "icarus")
WAVES = os.environ.get("WAVES", "0") == "1"

DESIGNS = {
    "tx": ("uart_tx", [RTL / "uart_tx.v"], "test_uart_tx"),
    "rx": ("uart_rx", [RTL / "uart_rx.v"], "test_uart_rx"),
    "loopback": ("uart_loopback",
                 [RTL / "uart_tx.v", RTL / "uart_rx.v", TB / "uart_loopback.v"],
                 "test_loopback"),
}


@pytest.mark.parametrize("cpb", [16, 17])
@pytest.mark.parametrize("design", list(DESIGNS))
def test_design(design, cpb):
    toplevel, sources, module = DESIGNS[design]
    build_dir = ROOT / "sim_build" / f"{design}_cpb{cpb}"
    runner = get_runner(SIM)
    runner.build(
        sources=sources,
        hdl_toplevel=toplevel,
        parameters={"CLKS_PER_BIT": cpb},
        build_dir=build_dir,
        waves=WAVES,
        always=True,
    )
    runner.test(
        hdl_toplevel=toplevel,
        test_module=module,
        test_dir=TESTS,
        build_dir=build_dir,
        waves=WAVES,
    )
