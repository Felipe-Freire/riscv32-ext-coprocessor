#!/usr/bin/env python3
"""Merge the coverage of xrun runs in IMC, then write summary, functional, and HTML reports.

Usage: cov_merge.py --out DIR [--map SRC=DST ...] [--refine FILE] <run dir> [<run dir> ...]

Called by `make regress COV=1` with the run directories of the runs that passed, one call per
block; can also be run by hand. Each run directory is a build/sim/xrun/<run>/ (or an arch-test
case directory) in which xrun wrote cov_work/scope/<test>/ (-coverage all -covtest).

Runs are merged with -initial_model union_all so distinct testbenches of a block coexist without
being dropped. Optional --map SRC=DST entries add IMC `merge_config -source SRC -target DST`
projections (e.g. tb_rv32_core_cosim.dut=tb_core.dut so arch-test and UVM fold into one DUT).

Writes in DIR:
    merged/          the merged database (imc -load DIR/merged opens it)
    summary.txt      coverage per metric and instance
    dut_summary.txt  cumulative DUT & covergroup summary
    functional.txt   detailed covergroup / coverpoint / bin hit report
    uncovered.txt    uncovered functional bins (closure checklist)
    assertions.txt   SVA assertion coverage summary
    html/            the detailed HTML report
    imc.log          the log of IMC, plus merge.tcl and runs.txt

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


def print_brief_summary(out):
    """Print top-level lines from dut_summary.txt / summary.txt and covergroup totals."""
    for label, fname in (("DUT", "dut_summary.txt"), ("All", "summary.txt")):
        path = os.path.join(out, fname)
        if not os.path.isfile(path):
            continue
        with open(path, errors="replace") as f:
            lines = [l.rstrip() for l in f if l.strip()]
        if lines:
            print(f"[cov] --- {label} summary ({os.path.relpath(path)}) ---")
            for l in lines[:24]:
                print(f"[cov]   {l}")
            break


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("runs", nargs="+", help="run directories containing cov_work/")
    parser.add_argument("--out", required=True, help="output directory")
    parser.add_argument("--map", action="append", default=[], metavar="SRC=DST",
                        help="IMC merge_config instance mapping (repeatable)")
    parser.add_argument("--refine", help="optional IMC refinement/exclusion file (.vRefine)")
    parser.add_argument("--imc", default=os.environ.get("IMC", "imc"), help="IMC executable")
    args = parser.parse_args()

    # Preserve input order (callers may place primary-model runs first when using --map) while
    # removing duplicate directories.
    seen, ordered_runs = set(), []
    for r in args.runs:
        ar = os.path.abspath(r)
        if ar not in seen:
            seen.add(ar)
            ordered_runs.append(ar)

    tests = [t for r in ordered_runs for t in test_dirs(r)]
    missing = [r for r in ordered_runs if not test_dirs(r)]
    for run in missing:
        print(f"[cov] No coverage in {run} (run with COV=1)", file=sys.stderr)
    if not tests:
        print("[cov] Nothing to merge", file=sys.stderr)
        return 1
    if shutil.which(args.imc) is None:
        print(f"[cov] {args.imc} not found in PATH (Cadence IMC)", file=sys.stderr)
        return 1

    map_cmds = []
    mapped_sources = set()
    for spec in args.map:
        if "=" not in spec:
            print(f"[cov] Invalid --map '{spec}' (expected SRC=DST)", file=sys.stderr)
            return 1
        src, dst = (p.strip() for p in spec.split("=", 1))
        map_cmds.append(f"merge_config -source {src} -target {dst}\n")
        mapped_sources.add(src)

    dut_insts = [
        "tb_top.dut", "tb_top.dut.u_core", "tb_top.dut.u_bus", "tb_top.dut.u_dma",
        "tb_top.dut.u_coproc", "tb_top.dut.u_timer", "tb_top.dut.u_gpio",
        "tb_top.dut.u_fetch", "tb_top.dut.u_bootrom", "tb_top.dut.u_itcm",
        "tb_top.dut.u_dtcm", "{tb_top.dut.gen_l2[0]}", "{tb_top.dut.gen_l2[1]}",
        "tb_dma.dut", "tb_dma.dut.u_regs", "tb_dma.dut.u_ch_a", "tb_dma.dut.u_ch_a.u_addr_gen",
        "tb_dma.dut.u_ch_b", "tb_dma.dut.u_ch_b.u_addr_gen", "tb_dma.dut.u_ch_c",
        "tb_dma.dut.u_ch_c.u_addr_gen",
        "tb_coproc.dut", "tb_coproc.dut.u_regs", "tb_coproc.dut.u_core",
        "tb_coproc.dut.u_fifo_a", "tb_coproc.dut.u_fifo_b", "tb_coproc.dut.u_fifo_c",
        "tb_core.dut", "tb_core.dut.u_if_stage", "tb_core.dut.u_id_stage",
        "tb_core.dut.u_ex_stage", "tb_core.dut.u_mem_stage",
        "tb_rv32_core_cosim.dut", "tb_rv32_core_cosim.dut.u_if_stage",
        "tb_rv32_core_cosim.dut.u_id_stage", "tb_rv32_core_cosim.dut.u_ex_stage",
        "tb_rv32_core_cosim.dut.u_mem_stage",
        "uvm_pkg.uvm_test_top.env",
    ]
    dut_insts = [i for i in dut_insts
                 if not any(i == s or i.startswith(s + ".") for s in mapped_sources)]

    out = os.path.abspath(args.out)
    os.makedirs(out, exist_ok=True)
    merged = os.path.join(out, "merged")
    with open(os.path.join(out, "runs.txt"), "w") as f:
        f.write("\n".join(tests) + "\n")

    refine_cmd = ""
    if args.refine and os.path.isfile(args.refine):
        refine_cmd = f"load -refinement {os.path.abspath(args.refine)}\n"

    with open(os.path.join(out, "merge.tcl"), "w") as f:
        f.write(
            "".join(map_cmds) +
            f"merge -runfile {out}/runs.txt -out {merged} -overwrite -initial_model union_all\n"
            f"load -run {merged}\n"
            f"{refine_cmd}"
            f"report -summary -inst -metrics all -out {out}/summary.txt\n"
            f"catch {{report -summary -inst -cumulative on -local off -metrics all -out {out}/dut_summary.txt "
            f"{' '.join(dut_insts)}}}\n"
            f"catch {{report -detail -type -metrics covergroup -all -out {out}/functional.txt}}\n"
            f"catch {{report -detail -type -metrics covergroup -uncovered -out {out}/uncovered.txt}}\n"
            f"catch {{report -summary -inst -metrics assertion -out {out}/assertions.txt}}\n"
            f"report_metrics -out {out}/html -overwrite -detail -metrics all\n"
            "exit\n"
        )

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
    print_brief_summary(out)
    print(f"[cov] Reports: {os.path.relpath(out)}/{{summary,dut_summary,functional,uncovered,assertions}}.txt, "
          f"html/index.html; open with: imc -load {os.path.relpath(merged)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
