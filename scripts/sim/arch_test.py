#!/usr/bin/env python3
"""Run the riscv-arch-test ELFs on rv32_core and report which pass.

Each ELF runs through scripts/sim/verilator/run_act_elf.sh (tb_rv32_core_cosim on Verilator),
several at a time. Writes a summary with one line per test and the list of failures, and exits
with status 1 if any test failed. Called by `make arch-test` (verif/arch-test/arch-test.mk):

    arch_test.py --elf-dir build/arch-test/work/rv32-coproc/elfs --summary build/arch-test/summary.md \
        [--suites I,Zicsr] [--exclude InterruptsSm] [--jobs 8] [--timeout 2000000]
"""

import argparse
import concurrent.futures
import os
import subprocess
import sys
from pathlib import Path

PROJ_ROOT = Path(__file__).resolve().parents[2]
RUN_ELF = PROJ_ROOT / "scripts" / "sim" / "verilator" / "run_act_elf.sh"
BUILD_DIR = Path(os.environ.get("BUILD_DIR", PROJ_ROOT / "build"))
RUN_DIR = BUILD_DIR / "arch-test"   # where run_act_elf.sh writes its images and logs


def split(value):
    return {s for s in value.replace(",", " ").split() if s}


def run_one(elf, timeout):
    """Run one ELF; return (passed, reason). run_act_elf.sh leaves the log in RUN_DIR/<name>.log."""
    env = dict(os.environ, BUILD_DIR=str(BUILD_DIR), COSIM_TIMEOUT=str(timeout))
    proc = subprocess.run([str(RUN_ELF), "--elf", str(elf)], env=env, capture_output=True,
                          text=True, check=False)
    output = proc.stdout + proc.stderr
    if proc.returncode == 0:
        return True, ""
    for line in output.splitlines():
        if "timeout after" in line or "exited with code" in line or "errors" in line:
            return False, line.split(": ", 1)[-1].strip()
    lines = [l for l in output.splitlines() if l.strip()]
    return False, lines[-1].strip() if lines else f"exit status {proc.returncode}"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--elf-dir", type=Path, required=True)
    parser.add_argument("--summary", type=Path, required=True)
    parser.add_argument("--suites", default="", help="only these suites (directory names)")
    parser.add_argument("--exclude", default="", help="skip these suites")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    parser.add_argument("--timeout", type=int, default=2000000, help="cycles per test")
    args = parser.parse_args()

    suites, exclude = split(args.suites), split(args.exclude)
    elfs = []
    for elf in sorted(args.elf_dir.rglob("*.elf")):
        suite = elf.parent.name
        if (not suites or suite in suites) and suite not in exclude:
            elfs.append((suite, elf))
    if not elfs:
        sys.exit(f"arch_test.py: no ELFs under {args.elf_dir} (run make arch-test-elfs)")

    results = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        futures = {pool.submit(run_one, elf, args.timeout): (suite, elf)
                   for suite, elf in elfs}
        for done, future in enumerate(concurrent.futures.as_completed(futures), 1):
            suite, elf = futures[future]
            passed, reason = future.result()
            results[(suite, elf.stem)] = (passed, reason)
            print(f"[{done}/{len(elfs)}] {'PASS' if passed else 'FAIL'} {suite}/{elf.stem}"
                  + (f"  ({reason})" if reason else ""), flush=True)

    lines = ["# riscv-arch-test on rv32_core", "",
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
    print(f"\nSummary: {args.summary}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
