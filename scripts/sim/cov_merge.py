#!/usr/bin/env python3
"""Merge the coverage of xrun runs in IMC, then write a summary and an HTML report.

Usage: cov_merge.py --out DIR <run dir> [<run dir> ...]

Called by `make regress COV=1` with the run directories of the runs that passed, one call per
block; can also be run by hand. Each run directory is a build/sim/xrun/<run>/ in which xrun wrote
cov_work/scope/<test>/ (-coverage all -covtest). The runs are merged with -initial_model union_all,
so runs of different testbenches of the block (soc_top and bus_top, RTL and another MEM_TECH) add
up instead of being dropped. Writes in DIR:

    merged/        the merged database (imc -load DIR/merged opens it)
    summary.txt    coverage per metric and instance
    html/          the detailed report
    imc.log        the log of IMC, and merge.tcl, runs.txt, the commands and inputs it got

Exits 1 when no run has coverage or IMC fails.
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys


def test_dirs(run_dir):
    """The coverage tests xrun wrote in a run directory (one, unless -covtest changed)."""
    return sorted(d for d in glob.glob(os.path.join(run_dir, "cov_work", "*", "*"))
                  if os.path.isdir(d) and not os.path.basename(d).startswith("icc"))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("runs", nargs="+", help="run directories (build/sim/xrun/<run>/)")
    parser.add_argument("--out", required=True, help="output directory")
    parser.add_argument("--imc", default=os.environ.get("IMC", "imc"), help="IMC executable")
    args = parser.parse_args()

    tests = [t for r in args.runs for t in test_dirs(os.path.abspath(r))]
    missing = [r for r in args.runs if not test_dirs(os.path.abspath(r))]
    for run in missing:
        print(f"[cov] No coverage in {run} (run with COV=1)", file=sys.stderr)
    if not tests:
        print("[cov] Nothing to merge", file=sys.stderr)
        return 1
    if shutil.which(args.imc) is None:
        print(f"[cov] {args.imc} not found in PATH (Cadence IMC)", file=sys.stderr)
        return 1

    out = os.path.abspath(args.out)
    os.makedirs(out, exist_ok=True)
    merged = os.path.join(out, "merged")
    with open(os.path.join(out, "runs.txt"), "w") as f:
        f.write("\n".join(tests) + "\n")
    with open(os.path.join(out, "merge.tcl"), "w") as f:
        f.write(f"merge -runfile {out}/runs.txt -out {merged} -overwrite -initial_model union_all\n"
                f"load -run {merged}\n"
                f"report -summary -inst -metrics all -out {out}/summary.txt\n"
                f"report_metrics -out {out}/html -overwrite -detail -metrics all\n"
                "exit\n")

    print(f"[cov] Merging {len(tests)} runs -> {os.path.relpath(merged)}", flush=True)
    with open(os.path.join(out, "imc.log"), "w") as log:
        proc = subprocess.run([args.imc, "-licqueue", "-exec", os.path.join(out, "merge.tcl")],
                              cwd=out, stdout=log, stderr=subprocess.STDOUT)
    with open(os.path.join(out, "imc.log"), errors="replace") as log:
        errors = [l.rstrip() for l in log if l.startswith("*E") or l.startswith("*F")]
    if proc.returncode != 0 or errors or not os.path.isdir(merged):
        for line in errors[:10]:
            print(f"[cov] {line}", file=sys.stderr)
        print(f"[cov] FAIL: IMC exit status {proc.returncode}, see {os.path.relpath(out)}/imc.log",
              file=sys.stderr)
        return 1
    print(f"[cov] {os.path.relpath(out)}/summary.txt, html/index.html; "
          f"open with: imc -load {os.path.relpath(merged)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
