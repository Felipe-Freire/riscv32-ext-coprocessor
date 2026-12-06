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
| [`verif/verification-plan.md`](verif/verification-plan.md) | Features to verify, test list, coverage model, measured IMC metrics, sign-off criteria | Active (v0.7) |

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
| [`soc-top-level`](figures/soc-top-level.svg) | SoC blocks and how they connect (root README figure) |
| [`soc-overview`](figures/soc-overview.svg) | SoC verification overview (verification plan figure 1) |
| [`soc-architecture`](figures/soc-architecture.svg) | SoC detail: CPU subsystem, buses, DMA, coprocessor, clock domains |
| [`core-datapath`](figures/core-datapath.svg) | Core 5-stage pipeline datapath |
| [`schedule-gantt`](figures/schedule-gantt.svg) | Verification schedule Gantt chart (verification plan figure 3) |
| [`verification-envs-*`](figures/) | Verification environments: (a) [`rv32_core`](figures/verification-envs-rv32_verif_env.svg), (b) [`coproc_top`](figures/verification-envs-coproc_verif_env.svg), (c) [`soc_top`](figures/verification-envs-soc_verif_env.svg); source [`diagram/verification-envs.drawio`](diagram/verification-envs.drawio), one page each |

- **Name:** `<area>-<subject>.<ext>`, e.g. `core-pipeline.svg`, `coproc-mac-array.svg`.
- **Format:** prefer SVG. Use PNG only for screenshots (e.g. waveform captures).
- **Keep the source editable:** commit the source next to the export with the same base name
  (`coproc-fsm.drawio` + `coproc-fsm.svg`). Alternatively, save draw.io diagrams as `.drawio.svg`:
  the same file renders on GitHub and opens in draw.io for editing.
- **Timing diagrams:** write them in [WaveDrom](https://wavedrom.com) JSON (`<name>.wavedrom.json`)
  and export to SVG.
- **Background:** use an opaque white background so figures stay readable in GitHub dark mode.
- **Links:** always relative to the file doing the linking, e.g. from `rtl/README.md`:
  `![Datapath](../docs/figures/core-datapath.svg)`.

---
[← Back to project root](../README.md)
