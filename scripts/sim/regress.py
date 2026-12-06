#!/usr/bin/env python3
"""Run a regression list through `make sim` (and integrated ARCH_TEST=1), then print PASS/FAIL.

Usage:
    regress.py [--jobs N] [--out DIR] [--name NAME] [--tier TIER] [--sim SIM]
               [--tags TAGS] [--skip-uvm] [--cov-out DIR] [--cov-refine FILE]
               <list> [<list> ...]

Called by `make regress BLOCK=<block> [TIER=unit|uvm|gls|arch|smoke] [TAGS=...] JOBS=<n>`.
Each non-comment line holds `make sim` arguments, or `ARCH_TEST=1` to run the riscv-arch-test
(ACT4) suite via scripts/sim/arch_test.py.

Tags inside `.list` files:
    # [tag1, tag2]       section header applying to subsequent lines (`# []` clears)
    <args>  # @smoke     inline tag(s) merged with the active section tags

Reproducibility policy:
    Any `VAR=random` token (e.g. SEED=random) inside a `.list` file is rejected with an error.
    Use explicit fixed integer seeds so runs reproduce identically across machines and simulators.

With --cov-out (`make regress COV=1`), coverage of passing runs is merged in IMC per block into:
    <cov-out>/<block>/<tier>/
When `core` merges both UVM=core (`tb_core.dut`) and arch-test/cosim (`tb_rv32_core_cosim.dut`),
tb_rv32_core_cosim.dut is projected into tb_core.dut via IMC `merge_config` for one unified DB.
"""
import argparse
import glob
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

PROJ_ROOT = os.environ.get("PROJ_ROOT") or os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__))))
BUILD_DIR = os.environ.get("BUILD_DIR") or os.path.join(PROJ_ROOT, "build")
RISCV_DIR = os.environ.get("RISCV") or os.path.join(PROJ_ROOT, ".venv", "riscv")

SECTION_RE = re.compile(r"^\s*#\s*\[([^\]]*)\]\s*$")
INLINE_TAG_RE = re.compile(r"@([A-Za-z0-9_-]+)")


def split_tags(value):
    return {t.strip().lower() for t in value.replace(",", " ").split() if t.strip()}


def read_lists(paths, filter_tags=None, skip_uvm=False):
    """Parse list files -> (runs, skipped_uvm, errors). Each run is (block, args)."""
    runs = []
    skipped_uvm = 0
    errors = []
    for path in paths:
        rel = os.path.relpath(path, PROJ_ROOT)
        block = os.path.basename(os.path.dirname(os.path.abspath(path)))
        block = "" if block == "regress" else block
        section_tags = set()
        with open(path) as f:
            for lineno, raw in enumerate(f, 1):
                msec = SECTION_RE.match(raw)
                if msec:
                    section_tags = split_tags(msec.group(1))
                    continue
                code, _, comment = raw.partition("#")
                args = shlex.split(code)
                if not args:
                    continue
                for tok in args:
                    if "=" in tok and tok.split("=", 1)[1].strip().lower() == "random":
                        errors.append(
                            f"[regress] ERROR {rel}:{lineno}: non-reproducible '{tok}' is "
                            f"forbidden in regression lists; use a fixed integer seed."
                        )
                line_tags = section_tags | {t.lower() for t in INLINE_TAG_RE.findall(comment)}
                if filter_tags and not (line_tags & filter_tags):
                    continue
                if skip_uvm and any(a.startswith("UVM=") for a in args):
                    skipped_uvm += 1
                    continue
                runs.append((block, args))
    return runs, skipped_uvm, errors


def is_arch_test(args):
    return any(a == "ARCH_TEST=1" for a in args)


def run_name(args):
    """Short label for the PASS/FAIL table."""
    values = dict(a.split("=", 1) for a in args if "=" in a)
    if values.get("ARCH_TEST") == "1":
        extra = [a for a in args if a != "ARCH_TEST=1"]
        return " ".join(["riscv-arch-test"] + extra)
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
        if "SEED" in values and values["SEED"] != "1":
            name += f" seed {values['SEED']}"
    extra = [a for a in args
             if a.split("=", 1)[0] not in ("TB", "SW", "UVM", "TEST", "SEED", "PROG")]
    return " ".join([name] + extra)


def run_sim(index, block, args, out_dir):
    label = run_name(args)
    log_path = os.path.join(out_dir, f"{index:03d}_{re.sub(r'[^A-Za-z0-9]+', '_', label)}.log")
    start = time.time()
    with open(log_path, "w") as log:
        proc = subprocess.run(["make", "-C", PROJ_ROOT, "--no-print-directory", "sim"] + args,
                              stdout=log, stderr=subprocess.STDOUT)
    with open(log_path, errors="replace") as log:
        lines = log.readlines()
    result = [l.strip() for l in lines if l.startswith("[sim] ")]
    run_dir = next((m.group(1) for m in map(re.compile(r"^cd (\S+) && \{").match, lines) if m), None)
    if proc.returncode == 0:
        violations = re.search(r"\d+ timing violations", result[-1]) if result else None
        status, reason = "PASS", violations.group(0) if violations else ""
    else:
        status = "FAIL"
        reason = result[-1].split(": ", 1)[-1] if result else f"make exit status {proc.returncode}"
    values = dict(a.split("=", 1) for a in args if "=" in a)
    kind = "tb_core" if values.get("UVM") == "core" else (
        "tb_cosim" if ("SW" in values and "UVM" not in values) else "other"
    )
    cov_dirs = [(kind, run_dir)] if (status == "PASS" and run_dir) else []
    return status, block, label, time.time() - start, reason, log_path, cov_dirs


def run_arch_test(index, block, args, out_dir, sim, jobs, collect_cov):
    label = run_name(args)
    log_path = os.path.join(out_dir, f"{index:03d}_{re.sub(r'[^A-Za-z0-9]+', '_', label)}.log")
    values = dict(a.split("=", 1) for a in args if "=" in a)
    suites = values.get("ACT_EXTENSIONS", os.environ.get("ACT_EXTENSIONS", ""))
    exclude = values.get("ACT_EXCLUDE", os.environ.get("ACT_EXCLUDE", ""))
    timeout = values.get("ACT_TIMEOUT", os.environ.get("ACT_TIMEOUT", "2000000"))
    cov_list = os.path.join(out_dir, f"{index:03d}_arch_cov_runs.txt")
    if os.path.exists(cov_list):
        os.remove(cov_list)

    env = dict(os.environ)
    env["PATH"] = f"{os.path.join(RISCV_DIR, 'bin')}:{env.get('PATH', '')}"
    env["BUILD_DIR"] = BUILD_DIR

    start = time.time()
    if collect_cov and sim != "xrun":
        with open(log_path, "w") as log:
            log.write("[arch-test] COV=1 requires SIM=xrun (Verilator has no IMC coverage flow)\n")
        return "FAIL", block, label, 0.0, "COV=1 requires SIM=xrun", log_path, []

    with open(log_path, "w") as log:
        build_cmd = [
            "make", "-C", PROJ_ROOT, "--no-print-directory", "arch-test-elfs",
            f"JOBS={jobs}", f"ACT_EXTENSIONS={suites}", f"ACT_EXCLUDE={exclude}",
        ]
        p_elf = subprocess.run(build_cmd, stdout=log, stderr=subprocess.STDOUT, env=env)
        if p_elf.returncode != 0:
            return ("FAIL", block, label, time.time() - start,
                    f"arch-test-elfs exit status {p_elf.returncode}", log_path, [])

        if sim == "verilator":
            p_vl = subprocess.run(
                ["make", "-C", PROJ_ROOT, "--no-print-directory",
                 "SIM=verilator", "TB=tb_rv32_core_cosim", "sim-build"],
                stdout=log, stderr=subprocess.STDOUT, env=env,
            )
            if p_vl.returncode != 0:
                return ("FAIL", block, label, time.time() - start,
                        f"verilator build failed ({p_vl.returncode})", log_path, [])

        act_cmd = [
            sys.executable, os.path.join(PROJ_ROOT, "scripts", "sim", "arch_test.py"),
            "--elf-dir", os.path.join(BUILD_DIR, "arch-test", "work", "rv32-coproc", "elfs"),
            "--summary", os.path.join(BUILD_DIR, "arch-test", "summary.md"),
            "--suites", suites, "--exclude", exclude,
            "--sim", sim, "--jobs", str(jobs), "--timeout", str(timeout),
        ]
        if collect_cov:
            act_cmd += [
                "--cov",
                "--cov-file", os.path.join(PROJ_ROOT, "verif", "uvm", "core", "core.ccf"),
                "--no-merge",
                "--cov-list", cov_list,
            ]
        p_run = subprocess.run(act_cmd, stdout=log, stderr=subprocess.STDOUT, env=env)

    with open(log_path, errors="replace") as log:
        lines = log.readlines()
    summary = next((l.strip() for l in reversed(lines) if l.startswith("[arch-test] ")), "")
    counts = re.search(r"(\d+/\d+ passed)", summary)
    reason = counts.group(1) if counts else ""
    cov_dirs = []
    if p_run.returncode == 0:
        if collect_cov and os.path.isfile(cov_list):
            with open(cov_list) as f:
                cov_dirs = [("tb_cosim", l.strip()) for l in f if l.strip()]
        return "PASS", block, label, time.time() - start, reason, log_path, cov_dirs
    return ("FAIL", block, label, time.time() - start,
            reason or f"arch_test.py exit status {p_run.returncode}", log_path, [])


def merge_coverage(results, cov_root, tier, refine=None):
    """Merge coverage of passing runs into <cov_root>/<block>/<tier>/ (one IMC DB per block)."""
    by_block = {}
    for status, block, _, _, _, _, cov_entries in results:
        if status == "PASS" and cov_entries:
            by_block.setdefault(block or "all", []).extend(cov_entries)
    if not by_block:
        print("[cov] No passing run to merge", file=sys.stderr)
        return True
    failed = False
    for block, entries in sorted(by_block.items()):
        out = os.path.join(cov_root, block, tier)
        if os.path.isdir(out):
            shutil.rmtree(out)
        kinds = {k for k, _ in entries}
        # Put tb_core runs first when projecting tb_rv32_core_cosim.dut -> tb_core.dut so the
        # primary IMC model already contains tb_core.dut.
        if block == "core" and "tb_core" in kinds and "tb_cosim" in kinds:
            primary = sorted({d for k, d in entries if k == "tb_core"})
            rest = sorted({d for k, d in entries if k != "tb_core"})
            run_dirs = primary + rest
            map_args = ["--map", "tb_rv32_core_cosim.dut=tb_core.dut"]
        else:
            run_dirs = sorted({d for _, d in entries})
            map_args = []
        cmd = [sys.executable, os.path.join(PROJ_ROOT, "scripts", "sim", "cov_merge.py"),
               "--out", out] + map_args
        if refine:
            cmd += ["--refine", refine]
        proc = subprocess.run(cmd + run_dirs)
        failed |= proc.returncode != 0
    return failed


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("lists", nargs="+", help="regression list files")
    parser.add_argument("--jobs", type=int, default=1, help="simulations at the same time")
    parser.add_argument("--out", default=os.path.join(BUILD_DIR, "regress"),
                        help="directory of the run logs")
    parser.add_argument("--name", help="subdirectory of --out (default: names of lists)")
    parser.add_argument("--tier", help="tier name for coverage path <cov-out>/<block>/<tier>/")
    parser.add_argument("--sim", default=os.environ.get("SIM", "xrun"),
                        help="simulator (xrun or verilator)")
    parser.add_argument("--tags", default="", help="only run entries matching these tags")
    parser.add_argument("--skip-uvm", action="store_true",
                        help="skip UVM= lines (used by virtual TIER=smoke on SIM=verilator)")
    parser.add_argument("--cov-out", help="root directory for merged IMC databases")
    parser.add_argument("--cov-refine", default="", help="optional manual .vRefine file")
    args = parser.parse_args()

    filter_tags = split_tags(args.tags)
    runs, skipped_uvm, errors = read_lists(args.lists, filter_tags=filter_tags,
                                           skip_uvm=args.skip_uvm)
    if errors:
        for err in errors:
            print(err, file=sys.stderr)
        return 1
    if skipped_uvm:
        print(f"[regress] Skipping {skipped_uvm} UVM run(s) (SIM={args.sim})")
    if not runs:
        tag_msg = f" matching TAGS={args.tags}" if filter_tags else ""
        print(f"[regress] No runs found{tag_msg}", file=sys.stderr)
        return 1

    default_name = "+".join(os.path.splitext(os.path.basename(l))[0] for l in args.lists)
    name = args.name or default_name
    tier = args.tier or os.path.basename(name)
    out_dir = os.path.join(args.out, name)
    os.makedirs(out_dir, exist_ok=True)
    for old in glob.glob(os.path.join(out_dir, "*.log")) + glob.glob(os.path.join(out_dir, "*_arch_cov_runs.txt")):
        os.remove(old)

    lists = " ".join(os.path.relpath(l, PROJ_ROOT) for l in args.lists)
    tag_note = f" [tags: {','.join(sorted(filter_tags))}]" if filter_tags else ""
    print(f"[regress] {len(runs)} run(s) from {lists}{tag_note}, {args.jobs} at a time", flush=True)

    sim_jobs = [(i + 1, b, r) for i, (b, r) in enumerate(runs) if not is_arch_test(r)]
    arch_jobs = [(i + 1, b, r) for i, (b, r) in enumerate(runs) if is_arch_test(r)]

    results = []
    if sim_jobs:
        with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
            futures = [pool.submit(run_sim, idx, b, r, out_dir) for idx, b, r in sim_jobs]
            for future in futures:
                res = future.result()
                results.append(res)
                status, block, label, seconds, reason = res[:5]
                print(f"[regress] {status} {block + ': ' if block else ''}{label} ({seconds:.0f} s)"
                      f"{': ' + reason if reason else ''}", flush=True)

    # Run integrated ARCH_TEST=1 entries sequentially with the full --jobs budget (each runs 84 ELFs
    # in parallel internally via arch_test.py).
    for idx, b, r in arch_jobs:
        print(f"[regress] Running {b + ': ' if b else ''}{run_name(r)} ({args.sim}, {args.jobs} jobs)...",
              flush=True)
        res = run_arch_test(idx, b, r, out_dir, args.sim, max(1, args.jobs), bool(args.cov_out))
        results.append(res)
        status, block, label, seconds, reason = res[:5]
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

    cov_failed = (
        merge_coverage(results, args.cov_out, tier, refine=args.cov_refine or None)
        if args.cov_out else False
    )
    return 1 if failed or cov_failed else 0


if __name__ == "__main__":
    sys.exit(main())
