#!/usr/bin/env python3
"""Run the riscv-arch-test ELFs on rv32_core and report which pass.

Supports two simulator backends:
  - verilator (default): runs each ELF through scripts/sim/verilator/run_act_elf.sh.
  - xrun: elaborates tb_rv32_core_cosim once and runs each ELF via `xrun -R`, optionally
    collecting Xcelium coverage (--cov) and merging all passing runs in IMC via cov_merge.py.

Writes a summary with one line per suite and the list of failures, and exits with status 1 if
any test failed. Called by `make arch-test` (verif/arch-test/arch-test.mk):

    arch_test.py --elf-dir build/arch-test/work/rv32-coproc/elfs --summary build/arch-test/summary.md \
        [--suites I,Zicsr] [--exclude InterruptsSm] [--sim verilator|xrun] [--cov] \
        [--jobs 8] [--timeout 2000000]
"""

import argparse
import concurrent.futures
import os
import shutil
import subprocess
import sys
from pathlib import Path

PROJ_ROOT = Path(__file__).resolve().parents[2]
RUN_ELF = PROJ_ROOT / "scripts" / "sim" / "verilator" / "run_act_elf.sh"
ELF2HEX = PROJ_ROOT / "scripts" / "utils" / "elf2hex.py"
COV_MERGE = PROJ_ROOT / "scripts" / "sim" / "cov_merge.py"
BUILD_DIR = Path(os.environ.get("BUILD_DIR", PROJ_ROOT / "build"))
RUN_DIR = BUILD_DIR / "arch-test"
RAM_BASE = os.environ.get("RAM_BASE", "0x80000000")
XRUN_SNAPSHOT = "tb_rv32_core_cosim_act"


def split(value):
    return {s for s in value.replace(",", " ").split() if s}


def failure_reason(output, returncode):
    for line in output.splitlines():
        if "timeout after" in line or "exited with code" in line or "errors" in line or "*E," in line or "*F," in line:
            return line.split(": ", 1)[-1].strip()
    lines = [l for l in output.splitlines() if l.strip()]
    return lines[-1].strip() if lines else f"exit status {returncode}"


def run_one_verilator(elf, timeout):
    """Run one ELF on Verilator via run_act_elf.sh; return (passed, reason, None)."""
    env = dict(os.environ, BUILD_DIR=str(BUILD_DIR), COSIM_TIMEOUT=str(timeout))
    proc = subprocess.run([str(RUN_ELF), "--elf", str(elf)], env=env, capture_output=True,
                          text=True, check=False)
    output = proc.stdout + proc.stderr
    if proc.returncode == 0:
        return True, "", None
    return False, failure_reason(output, proc.returncode), None


def elaborate_xrun(snap_dir, cov, cov_file):
    """Compile and elaborate tb_rv32_core_cosim once for fast parallel `xrun -R` runs."""
    xrun = os.environ.get("XRUN", "xrun")
    if shutil.which(xrun) is None:
        sys.exit(f"arch_test.py: {xrun} not found in PATH")
    snap_dir.mkdir(parents=True, exist_ok=True)
    xmlib = snap_dir / "xcelium.d"
    cmd = [
        xrun, "-64bit", "-sv", "-timescale", "1ns/1ps", "-licqueue", "-elaborate",
        "-xmlibdirname", str(xmlib), "-snapshot", XRUN_SNAPSHOT,
        "-l", str(snap_dir / "elab.log"),
        "-define", "RVFI",
        "-f", str(PROJ_ROOT / "rtl" / "core" / "core.f"),
        str(PROJ_ROOT / "verif" / "unit" / "core" / "tb_rv32_core_cosim.sv"),
        "-top", "tb_rv32_core_cosim",
    ]
    if cov:
        cmd += ["-coverage", "all", "-covworkdir", str(snap_dir / "cov_work")]
        if cov_file:
            cmd += ["-covfile", str(cov_file)]
    print(f"[arch-test] Elaborating {XRUN_SNAPSHOT} ({'COV=1' if cov else 'no cov'})...", flush=True)
    proc = subprocess.run(cmd, cwd=snap_dir, capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        sys.stderr.write(proc.stdout + proc.stderr)
        sys.exit(f"arch_test.py: xrun elaboration failed (see {snap_dir / 'elab.log'})")


def elf_tohost(elf):
    proc = subprocess.run(["riscv64-unknown-elf-nm", str(elf)], capture_output=True,
                          text=True, check=False)
    if proc.returncode != 0:
        return None
    for line in proc.stdout.splitlines():
        parts = line.split()
        if len(parts) >= 3 and parts[2] == "tohost":
            return parts[0]
    return None


def run_one_xrun(elf, timeout, snap_dir, cov):
    """Run one ELF against the pre-elaborated Xcelium snapshot."""
    xrun = os.environ.get("XRUN", "xrun")
    name = elf.stem
    RUN_DIR.mkdir(parents=True, exist_ok=True)
    hex_path = RUN_DIR / f"{name}.hex"
    conv = subprocess.run([sys.executable, str(ELF2HEX), str(elf), "-o", str(hex_path),
                           "--base", RAM_BASE], capture_output=True, text=True, check=False)
    if conv.returncode != 0:
        return False, failure_reason(conv.stdout + conv.stderr, conv.returncode), None
    tohost = elf_tohost(elf)
    if not tohost:
        return False, f"{elf.name} has no tohost symbol", None

    case_dir = snap_dir / "runs" / name
    case_dir.mkdir(parents=True, exist_ok=True)
    log_path = RUN_DIR / f"{name}.log"
    cmd = [
        xrun, "-64bit", "-licqueue", "-R",
        "-xmlibdirname", str(snap_dir / "xcelium.d"),
        "-snapshot", XRUN_SNAPSHOT,
        "-l", str(log_path),
        f"+HEX={hex_path}", f"+TOHOST={tohost}", f"+TIMEOUT={timeout}",
    ]
    if cov:
        cov_work = case_dir / "cov_work"
        if cov_work.exists():
            shutil.rmtree(cov_work)
        cmd += ["-covworkdir", str(cov_work), "-covtest", name, "-covoverwrite"]
    proc = subprocess.run(cmd, cwd=case_dir, capture_output=True, text=True, check=False)
    text = log_path.read_text(errors="replace") if log_path.exists() else (proc.stdout + proc.stderr)
    has_pass = any(line.startswith("PASS") for line in text.splitlines())
    if proc.returncode == 0 and has_pass:
        return True, "", (case_dir if cov else None)
    return False, failure_reason(text, proc.returncode), None


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--elf-dir", type=Path, required=True)
    parser.add_argument("--summary", type=Path, required=True)
    parser.add_argument("--suites", default="", help="only these suites (directory names)")
    parser.add_argument("--exclude", default="", help="skip these suites")
    parser.add_argument("--sim", choices=("verilator", "xrun"), default="verilator")
    parser.add_argument("--cov", action="store_true", help="collect Xcelium IMC coverage (xrun only)")
    parser.add_argument("--cov-file", type=Path, default=None, help="Xcelium .ccf file")
    parser.add_argument("--cov-out", type=Path, default=None, help="IMC merged coverage directory")
    parser.add_argument("--cov-list", type=Path, default=None,
                        help="write passing coverage run directories to this file")
    parser.add_argument("--no-merge", action="store_true",
                        help="skip standalone IMC merge (used when regress.py merges)")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    parser.add_argument("--timeout", type=int, default=2000000, help="cycles per test")
    args = parser.parse_args()

    if args.cov and args.sim != "xrun":
        sys.exit("arch_test.py: --cov requires --sim xrun")

    suites, exclude = split(args.suites), split(args.exclude)
    elfs = []
    for elf in sorted(args.elf_dir.rglob("*.elf")):
        suite = elf.parent.name
        if (not suites or suite in suites) and suite not in exclude:
            elfs.append((suite, elf))
    if not elfs:
        sys.exit(f"arch_test.py: no ELFs under {args.elf_dir} (run make arch-test-elfs)")

    snap_dir = RUN_DIR / ("xrun_cov" if args.cov else "xrun")
    if args.sim == "xrun":
        elaborate_xrun(snap_dir, args.cov, args.cov_file)

    results = {}
    cov_dirs = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        if args.sim == "xrun":
            futures = {pool.submit(run_one_xrun, elf, args.timeout, snap_dir, args.cov): (suite, elf)
                       for suite, elf in elfs}
        else:
            futures = {pool.submit(run_one_verilator, elf, args.timeout): (suite, elf)
                       for suite, elf in elfs}
        for done, future in enumerate(concurrent.futures.as_completed(futures), 1):
            suite, elf = futures[future]
            passed, reason, cdir = future.result()
            results[(suite, elf.stem)] = (passed, reason)
            if passed and cdir is not None:
                cov_dirs.append(str(cdir))
            print(f"[{done}/{len(elfs)}] {'PASS' if passed else 'FAIL'} {suite}/{elf.stem}"
                  + (f"  ({reason})" if reason else ""), flush=True)

    lines = [f"# riscv-arch-test on rv32_core ({args.sim})", "",
             "| Suite | Pass | Fail |", "|---|---:|---:|"]
    for suite in sorted({s for s, _ in results}):
        rows = [p for (s, _), (p, _) in results.items() if s == suite]
        lines.append(f"| {suite} | {sum(rows)} | {len(rows) - sum(rows)} |")
    total_pass = sum(p for p, _ in results.values())
    lines.append(f"| **Total** | **{total_pass}** | **{len(results) - total_pass}** |")
    failures = sorted(k for k, (p, _) in results.items() if not p)
    if failures:
        lines += ["", "## Failures", ""]
        lines += [f"- `{s}/{t}`: {results[(s, t)][1]} (log: {RUN_DIR / t}.log)" for s, t in failures]
    args.summary.parent.mkdir(parents=True, exist_ok=True)
    args.summary.write_text("\n".join(lines) + "\n")
    print("\n" + "\n".join(l for l in lines if l.startswith("|")))
    print(f"\n[arch-test] {total_pass}/{len(results)} passed ({args.sim})")
    print(f"Summary: {args.summary}")

    if args.cov and args.cov_list is not None:
        args.cov_list.parent.mkdir(parents=True, exist_ok=True)
        args.cov_list.write_text("\n".join(sorted(cov_dirs)) + ("\n" if cov_dirs else ""))

    cov_failed = False
    if args.cov and cov_dirs and not args.no_merge:
        cov_out = args.cov_out or (BUILD_DIR / "cov" / "xrun" / "core" / "arch")
        mcmd = [sys.executable, str(COV_MERGE), *sorted(cov_dirs), "--out", str(cov_out)]
        mproc = subprocess.run(mcmd, check=False)
        if mproc.returncode != 0:
            cov_failed = True

    sys.exit(1 if (failures or cov_failed) else 0)


if __name__ == "__main__":
    main()
