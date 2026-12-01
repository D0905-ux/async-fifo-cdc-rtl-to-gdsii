# Asynchronous FIFO (Clock-Domain Crossing) — RTL, Verification & GDSII

A parameterized dual-clock FIFO in Verilog using **Gray-code pointers** and **2-FF synchronizers**, verified with a 16-test self-checking testbench, and taken through the open-source **LibreLane** flow on **SkyWater Sky130A** with clean DRC, LVS and antenna checks.

![Sky130A layout of the async FIFO](results/layout_sky130.png)

## Architecture

```mermaid
flowchart LR
  subgraph W["Write domain (w_clk)"]
    WP["wptr_handler<br/>bin + Gray ptr, full"]
  end
  subgraph R["Read domain (r_clk)"]
    RP["rptr_handler<br/>bin + Gray ptr, empty"]
  end
  MEM[("fifo_mem<br/>DEPTH x DATA_WIDTH")]
  WP -- "w_ptr_b" --> MEM
  RP -- "r_ptr_b" --> MEM
  WP -- "w_ptr_gr" --> S1["2-FF sync"] --> RP
  RP -- "r_ptr_gr" --> S2["2-FF sync"] --> WP
```

| Module | File | Role |
|---|---|---|
| `async_fifo` | `rtl/Top_Module.v` | Top level; parameters `DEPTH=32`, `DATA_WIDTH=8` |
| `wptr_handler` | `rtl/write_pointer_handler.v` | Binary → Gray write pointer, generates `full` |
| `rptr_handler` | `rtl/read_pointer_handler.v` | Binary → Gray read pointer, generates `empty` |
| `two_ff_synchronizer` | `rtl/2_ff_synchronizer.v` | Moves Gray pointers across clock domains |
| `fifo_mem` | `rtl/fifo_memory.v` | Dual-clock memory array |

**Design choices**

- Pointers are `log2(DEPTH)+1` bits; the extra MSB distinguishes full from empty after wrap-around.
- Only **Gray-coded** pointers cross clock domains, so at most one bit changes per increment and a synchronizer can never capture an inconsistent multi-bit value.
- `full` / `empty` are computed from the *next* pointer value and registered, so a flag asserts on the cycle the last slot is written/read. Synchronizer lag can only make a flag late in the safe direction (conservative `full`/`empty`), never cause overflow/underflow.
- Full condition (Cummings style): next write Gray pointer equals the synchronized read Gray pointer with its top two bits inverted.
- Read data is registered, so `r_data` is valid one `r_clk` after `r_en`.

## Verification

`tb/async_fifo_tb.v` is a self-checking testbench with a scoreboard reference model.

| # | Test |
|---|---|
| 1–2 | Reset values; single write/read |
| 3–6 | Fill to full (exact flag), overflow ignored, drain to empty (order check), underflow ignored |
| 7 | Pointer wrap-around from every pointer offset |
| 8–9 | Full→not-full→full and empty→not-empty→empty |
| 10 | Simultaneous read and write |
| 11–14 | Random traffic: fast writer/slow reader, slow writer/fast reader, odd phase offset, near-equal drifting clocks |
| 15–16 | Asynchronous reset mid-traffic; reset while full, then refill |

Result: **16 tests, 35,202 checks, 0 errors — PASS.** `tb/simple_fifo_tb.v` is a smaller 7-case version that is easier to read.

```bash
make sim          # full regression
make sim-quick    # 7 small cases
```

Requires [Icarus Verilog](https://steveicarus.github.io/iverilog/).

## Physical design (LibreLane, Sky130A)

```bash
librelane librelane/config.json
```

Both clocks constrained at **20 ns (50 MHz)**; 40 % core utilisation target.

| Metric | Result |
|---|---|
| Die size | 191.1 × 201.8 µm |
| Standard cells (excl. fill/tap) | 1,726 (312 sequential) |
| Core utilisation | 56 % |
| Setup WNS, worst of 9 corners | **+11.61 ns**, 0 violations |
| Hold WNS, worst of 9 corners | **+0.12 ns**, 0 violations |
| Routing DRC | 0 (converged 253 → 45 → 32 → 0) |
| Magic DRC / KLayout DRC / LVS / antenna | **0 / 0 / 0 / 0** |
| Total power (OpenSTA estimate) | ≈ 2.8 mW |
| Worst IR drop | 0.4 mV |

**Known open items** (reported as-is, not hidden):

- 275 max-slew violations at the slow corner (`ss_100C_1v60`) and 5 max-fanout violations; none at typical/fast corners.
- 6 Verilator lint warnings.
- Power is a vectorless estimate.

## Limitations / next steps

- [ ] Constrain the clock crossing explicitly (`set_clock_groups -asynchronous`, `set_max_delay` / skew checks on Gray pointer paths) instead of relying on the default SDC
- [ ] Formal / CDC-lint pass (e.g. SymbiYosys properties for no-overflow, no-underflow, data ordering)
- [ ] Replace the flop-array memory with an SRAM macro for large depths
- [ ] Add almost-full / almost-empty flags

## Repository layout

```
rtl/          Verilog source (top: Top_Module.v includes the rest)
tb/           async_fifo_tb.v (full), simple_fifo_tb.v (quick)
librelane/    LibreLane config
results/      Layout render
```

## References

- C. E. Cummings, *Simulation and Synthesis Techniques for Asynchronous FIFO Design*, SNUG 2002.

## License

MIT — see [LICENSE](LICENSE).
