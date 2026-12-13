# Documentation tools

| Script | What it does |
|---|---|
| [`slide_figs.py`](slide_figs.py) | The diagrams of [`docs/figures`](../figures/) as PDF for the slides, without their title band (the slide title replaces it) |

## PDF figures for the slides

On the project environment (`make venv` installs CairoSVG), from the repository root:

```bash
.venv/bin/python docs/tools/slide_figs.py                                   # all 11 -> build/figures/
.venv/bin/python docs/tools/slide_figs.py -o <deck>/figs                    # straight into the deck
.venv/bin/python docs/tools/slide_figs.py docs/figures/soc-top-level.svg    # only this one
```

The PDFs are build output (`build/` is not in git). The deck lives outside the repository; its
`figs/` folder takes these files with the same names.

| PDF | Source in [`docs/diagram`](../diagram/), page |
|---|---|
| `soc-top-level` | `soc-top-level.drawio` |
| `soc-architecture-<page>` | `soc-architecture.drawio`: 1 `cpu`, 2 `interconnect`, 3 `dma`, 4 `coprocessor`, 5 `memories`, 6 `peripherals` |
| `verification-envs-<page>` | `verification-envs.drawio`: 1 `rv32_verif_env`, 2 `coproc_verif_env`, 3 `dma_verif_env`, 4 `soc_verif_env` |

**After editing a diagram in draw.io**, export the page twice:

- the SVG of `docs/figures` (File → Export as → SVG, light appearance), for the documentation;
- its PDF for the deck, from draw.io itself: select everything but the title, then File → Export
  as → PDF, with **Crop** and **Selection**. Or, on the command line of draw.io desktop (keeps the
  title):

  ```bash
  drawio -x -f pdf --crop -p 4 -o build/figures/verification-envs-soc_verif_env.pdf docs/diagram/verification-envs.drawio
  ```

`slide_figs.py` skips an SVG exported by draw.io, and says so: its title is not in the same
place, so the 50 px cut would be wrong.

**Style of the diagrams**, so edits stay consistent: bold Helvetica; black or white text only;
vivid fills (blue `#1565C0` blocks, amber `#FFB300` interconnect, red `#D32F2F` bridges,
CDC and checkers, green `#2E7D32` synchronizers and reference models, `#212121` DUT); a legend
on every page; block names, not run results; 14 px or more on the 840 px canvas, so the text
stays readable on a projector.

---
[← Back to documentation](../README.md)
