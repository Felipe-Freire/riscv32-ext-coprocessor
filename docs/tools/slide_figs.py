#!/usr/bin/env python3
"""Slide figures: docs/figures/*.svg -> PDF, without the title band.

The slide title replaces the title of each diagram, which sits in the top 50 px of the SVGs of
docs/figures. Runs from any directory, on the project environment (`make venv`: CairoSVG):

    .venv/bin/python docs/tools/slide_figs.py                  # the 11 figures -> build/figures/
    .venv/bin/python docs/tools/slide_figs.py -o <dir>         # into <dir> (e.g. the figs/ of the deck)
    .venv/bin/python docs/tools/slide_figs.py <file.svg>...    # only these

An SVG exported again by draw.io does not start at y = 0, so cutting 50 px would cut the wrong
band: it is skipped (exit status 1); export its PDF from draw.io instead (docs/tools/README.md).
"""
import argparse
import re
import sys
from pathlib import Path

import cairosvg

REPO = Path(__file__).resolve().parents[2]
FIGURES = REPO / 'docs' / 'figures'
OUT = REPO / 'build' / 'figures'
TITLE_PX = 50
FIGS = ['soc-top-level', 'soc-architecture-*', 'verification-envs-*']
# root <svg> of a figure that starts at 0 0: height="H" viewBox="0 0 W H"
ROOT = re.compile(r'height="(\d+)" viewBox="0 0 (\d+) \1"')


def convert(svg, out):
    text = svg.read_text()
    m = ROOT.search(text)
    if not m:
        print(f'skip {svg.name}: does not start at 0 0 (exported by draw.io?), '
              'export its PDF from draw.io')
        return False
    h, w = int(m[1]) - TITLE_PX, m[2]
    text = text.replace(m[0], f'height="{h}" viewBox="0 {TITLE_PX} {w} {h}"', 1)
    pdf = out / f'{svg.stem}.pdf'
    cairosvg.svg2pdf(bytestring=text.encode(), write_to=str(pdf))
    print(f'{pdf}  {w} x {h}')
    return True


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('svgs', nargs='*', type=Path, help='SVGs to convert (default: the 11 figures)')
    ap.add_argument('-o', '--out', type=Path, default=OUT, help=f'output directory (default: {OUT})')
    args = ap.parse_args()
    svgs = args.svgs or [f for pattern in FIGS for f in sorted(FIGURES.glob(f'{pattern}.svg'))]
    args.out.mkdir(parents=True, exist_ok=True)
    sys.exit(0 if all([convert(svg, args.out) for svg in svgs]) else 1)
