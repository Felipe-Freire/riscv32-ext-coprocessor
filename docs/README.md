# Documentation

Index of all project documentation. Add a row here whenever you add a document.

## Specifications

The specification lives in the READMEs next to the RTL, so it changes together with the code:

| Topic | Location |
|---|---|
| Memory map, matrix buffers, interrupts, clocks, interfaces between blocks | [`rtl/top/`](../rtl/top/README.md) |
| Core: instructions, CSRs, traps, ports | [`rtl/core/`](../rtl/core/README.md) |
| DMA: channels, registers, ports | [`rtl/dma/`](../rtl/dma/README.md) |
| Interconnect: buses, address decode, error responses, latency, timing | [`rtl/bus/`](../rtl/bus/README.md) |
| Coprocessor: operation, matrix layout, registers, ports, CDC | [`rtl/coproc/`](../rtl/coproc/README.md) |
| Memories: Boot ROM, TCMs, L2 banks | [`rtl/mem/`](../rtl/mem/README.md) |
| Technology primitives (`prim_ram_1p`, synchronizers, `MEM_TECH`) | [`rtl/prim/`](../rtl/prim/README.md) |
| Timer and GPIO registers | [`rtl/periph/`](../rtl/periph/README.md) |
| Boot and matrix multiplication sequence from the core | [`sw/`](../sw/README.md) |

Longer micro-architecture documents, if needed later, go in [`spec/`](spec/).

## Verification

Verification strategy and coverage goals, in [`verif/`](verif/).

| Document | Contents | Status |
|---|---|---|
| [`verif/verification-plan.md`](verif/verification-plan.md) | Features to verify, test list, coverage model, measured IMC metrics, sign-off criteria | Active (v0.8) |

## Reports

Report files of the synthesis and timing runs the documentation quotes, copied from `build/` so
they stay with the code: [`reports/`](reports/README.md).

| Folder | Contents |
|---|---|
| [`reports/coproc-array/`](reports/coproc-array/README.md) | Three physical configurations of the systolic array (`coproc_top` with `Dim` = 4, 8, 16), synthesis and STA reports, at 10 ns and at tighter array clocks |
| [`reports/syn/`](reports/README.md#sign-off-netlists) | The sign-off netlists of every block top and `soc_top` (FreePDK45 `slow`, 10 ns): synthesis and STA summaries, timing, area, power |

## Tools

[`tools/`](tools/README.md): `slide_figs.py`, the diagrams of `figures/` as PDF for the
presentation (kept outside the repository), written to `build/figures/`.

## Guides

How-to documents for working in this repository, in [`guides/`](guides/).

| Document | Contents | Status |
|---|---|---|
| [`guides/setup.md`](guides/setup.md) | A new machine: requirements, clone, `make venv riscv-tools freepdk45`, checks, problems | Done |
| `guides/running-simulations.md` | Running tests, regressions and viewing waveforms (see [`scripts/README.md`](../scripts/README.md) and `make help-sim` meanwhile) | Planned |

## Figures

All images and diagrams live in [`figures/`](figures/). Nothing image-like goes anywhere else.

| Figure | Contents |
|---|---|
| [`soc-top-level`](figures/soc-top-level.svg) | SoC blocks, buses, streams, interrupts (root README figure, verification plan figure 1) |
| `soc-architecture-*` | Inside each part, one page each of [`diagram/soc-architecture.drawio`](diagram/soc-architecture.drawio): [`cpu`](figures/soc-architecture-cpu.svg) (core pipeline, fetch and data ports), [`interconnect`](figures/soc-architecture-interconnect.svg) (`bus_top`), [`dma`](figures/soc-architecture-dma.svg), [`coprocessor`](figures/soc-architecture-coprocessor.svg) (CDC, skew, PE array), [`memories`](figures/soc-architecture-memories.svg) (macros), [`peripherals`](figures/soc-architecture-peripherals.svg) (timer, GPIO, clock and reset) |
| [`core-datapath`](figures/core-datapath.svg) | Core 5-stage pipeline datapath |
| [`schedule-gantt`](figures/schedule-gantt.svg) | Verification schedule Gantt chart (verification plan figure 3) |
| [`verification-envs-*`](figures/) | Verification environments (test, env, agents, scoreboards, models, DUT): (a) [`rv32_core`](figures/verification-envs-rv32_verif_env.svg), (b) [`coproc_top`](figures/verification-envs-coproc_verif_env.svg), (c) [`dma_top`](figures/verification-envs-dma_verif_env.svg), (d) [`soc_top`](figures/verification-envs-soc_verif_env.svg); source [`diagram/verification-envs.drawio`](diagram/verification-envs.drawio), one page each |

- **Name:** `<area>-<subject>.<ext>`, e.g. `core-pipeline.svg`, `coproc-mac-array.svg`.
- **Format:** prefer SVG. Use PNG only for screenshots (e.g. waveform captures).
- **Keep the source editable:** commit the source next to the export with the same base name
  (`coproc-fsm.drawio` + `coproc-fsm.svg`). Alternatively, save draw.io diagrams as `.drawio.svg`:
  the same file renders on GitHub and opens in draw.io for editing.
- **Slides:** the presentation takes the diagrams as PDF, made by one command; see
  [`tools/`](tools/README.md).
- **Timing diagrams:** write them in [WaveDrom](https://wavedrom.com) JSON (`<name>.wavedrom.json`)
  and export to SVG.
- **Background:** use an opaque white background so figures stay readable in GitHub dark mode.
- **Links:** always relative to the file doing the linking, e.g. from `rtl/README.md`:
  `![Datapath](../docs/figures/core-datapath.svg)`.

---
[← Back to project root](../README.md)
