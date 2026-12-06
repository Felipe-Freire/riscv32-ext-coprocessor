#!/usr/bin/env python3
"""Run a regression: every line of the lists through `make sim`, then a PASS/FAIL table.

Usage: regress.py [--jobs N] [--out DIR] [--name NAME] [--cov-out DIR] <list> [<list> ...]

Called by `make regress [BLOCK=<block>] [TIER=<tier>] JOBS=<n>`, with the lists
verif/regress/<block>/<tier>.list of that block, or of every block (or LIST=<lists>). A list has
one run per line, written as the arguments of `make sim`; '#' starts a comment:

    TB=tb_rv32_core
    SW=sort COSIM_GNT_WAIT=3 COSIM_RSP_WAIT=3 COSIM_WAIT_SEED=1
    UVM=coproc TEST=coproc_matmul_rand_test SEED=random PLUSARGS=+JOBS=20

SEED=random is replaced by a seed drawn here, so each run has its own directory and the table
shows the seed that reproduces it. Variables given to `make regress` (GLS=1, COV=1, ...) reach
every run. The table names the block of each run (the directory of its list). The output of each
run is in <out>/<name>/<n>_<run>.log, <name> being --name or the names of the lists, a directory
emptied at the start. Exits 1 when any run failed.

With --cov-out (`make regress COV=1`), the coverage of the runs that passed is merged in IMC
afterwards, one database per block, by cov_merge.py: <cov-out>/<name>/<block>/ (merged/,
summary.txt, html/). A failed merge also makes the exit status 1.
"""
import argparse
import glob
import os
import random
import re
import shlex
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

PROJ_ROOT = os.environ.get("PROJ_ROOT") or os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__))))


def read_lists(paths):
    """Returns the runs of all lists, each (block, make arguments); the block is the directory of
    the list under verif/regress."""
    runs = []
    for path in paths:
        block = os.path.basename(os.path.dirname(os.path.abspath(path)))
        block = "" if block == "regress" else block
        with open(path) as f:
            for line in f:
                args = shlex.split(line.split("#", 1)[0])
                if args:
                    runs.append((block, [a if a != "SEED=random"
                                         else f"SEED={random.randrange(1, 2**31)}" for a in args]))
    return runs


def run_name(args):
    """A short label for the table: TB, SW, or TEST plus SEED, plus the other arguments."""
    values = dict(a.split("=", 1) for a in args if "=" in a)
    if "TEST" in values:
        name = f"{values['TEST']} seed {values.get('SEED', '1')}"
        if "SW" in values:
            name += f" SW={values['SW']}"
        if "PROG" in values:
            name += f" PROG={values['PROG']}"
    elif "SW" in values:
        name = " ".join(filter(None, (values.get("TB"), f"SW={values['SW']}")))
    else:
        name = values.get("TB") or "?"
    extra = [a for a in args
             if a.split("=", 1)[0] not in ("TB", "SW", "UVM", "TEST", "SEED", "PROG")]
    return " ".join([name] + extra)


def run(index, block, args, out_dir):
    log_path = os.path.join(out_dir, f"{index:03d}_{re.sub(r'[^A-Za-z0-9]+', '_', run_name(args))}.log")
    start = time.time()
    with open(log_path, "w") as log:
        proc = subprocess.run(["make", "-C", PROJ_ROOT, "--no-print-directory", "sim"] + args,
                              stdout=log, stderr=subprocess.STDOUT)
    with open(log_path, errors="replace") as log:
        lines = log.readlines()
    result = [l.strip() for l in lines if l.startswith("[sim] ")]
    # The run directory, from the command make echoes for the simulator (SIM_RUN in sim.mk).
    run_dir = next((m.group(1) for m in map(re.compile(r"^cd (\S+) && \{").match, lines) if m), None)
    if proc.returncode == 0:
        violations = re.search(r"\d+ timing violations", result[-1]) if result else None
        status, reason = "PASS", violations.group(0) if violations else ""
    else:
        status = "FAIL"
        reason = result[-1].split(": ", 1)[-1] if result else f"make exit status {proc.returncode}"
    return status, block, run_name(args), time.time() - start, reason, log_path, run_dir


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("lists", nargs="+", help="regression list files")
    parser.add_argument("--jobs", type=int, default=1, help="simulations at the same time")
    parser.add_argument("--out", default=os.path.join(PROJ_ROOT, "build", "regress"),
                        help="directory of the run logs")
    parser.add_argument("--name", help="subdirectory of --out (default: the names of the lists)")
    parser.add_argument("--cov-out", help="merge the coverage of the passing runs under this directory")
    args = parser.parse_args()

    runs = read_lists(args.lists)
    if not runs:
        print("[regress] The lists have no runs", file=sys.stderr)
        return 1
    name = args.name or "+".join(os.path.splitext(os.path.basename(l))[0] for l in args.lists)
    out_dir = os.path.join(args.out, name)
    os.makedirs(out_dir, exist_ok=True)
    for old_log in glob.glob(os.path.join(out_dir, "*.log")):
        os.remove(old_log)
    lists = " ".join(os.path.relpath(l, PROJ_ROOT) for l in args.lists)
    print(f"[regress] {len(runs)} runs from {lists}, {args.jobs} at a time")

    results = []
    with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        futures = [pool.submit(run, i + 1, b, r, out_dir) for i, (b, r) in enumerate(runs)]
        for future in futures:
            results.append(future.result())
            status, block, label, seconds, reason = results[-1][:5]
            print(f"[regress] {status} {block + ': ' if block else ''}{label} ({seconds:.0f} s)"
                  f"{': ' + reason if reason else ''}", flush=True)

    bwidth = max([len("Block")] + [len(r[1]) for r in results])
    width = max(len(r[2]) for r in results)
    print(f"\n{'Status':<6}  {'Block':<{bwidth}}  {'Run':<{width}}  {'Time':>6}  Log / reason")
    for status, block, label, seconds, reason, log_path, _ in results:
        detail = os.path.relpath(log_path, PROJ_ROOT) + (f"  {reason}" if reason else "")
        print(f"{status:<6}  {block:<{bwidth}}  {label:<{width}}  {seconds:5.0f}s  {detail}")
    failed = sum(r[0] != "PASS" for r in results)
    print(f"\n[regress] {len(results) - failed} passed, {failed} failed")
    cov_failed = merge_coverage(results, os.path.join(args.cov_out, name)) if args.cov_out else False
    return 1 if failed or cov_failed else 0


def merge_coverage(results, cov_dir):
    """Merges the coverage of the passing runs, one IMC database per block. True if a merge failed."""
    by_block = {}
    for status, block, _, _, _, _, run_dir in results:
        if status == "PASS" and run_dir:
            by_block.setdefault(block or "all", []).append(run_dir)
    if not by_block:
        print("[cov] No passing run to merge", file=sys.stderr)
        return True
    failed = False
    for block, run_dirs in sorted(by_block.items()):
        out = os.path.join(cov_dir, block)
        if os.path.isdir(out):
            shutil.rmtree(out)
        cmd = [sys.executable, os.path.join(PROJ_ROOT, "scripts", "sim", "cov_merge.py"),
               "--out", out]
        refine = os.path.join(PROJ_ROOT, "verif", "uvm", block, f"{block}.vRefine")
        if os.path.isfile(refine):
            cmd += ["--refine", refine]
        proc = subprocess.run(cmd + sorted(set(run_dirs)))
        failed |= proc.returncode != 0
    return failed


if __name__ == "__main__":
    sys.exit(main())
