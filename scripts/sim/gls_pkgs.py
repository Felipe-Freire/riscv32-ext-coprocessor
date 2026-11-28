#!/usr/bin/env python3
"""Packages, interfaces and include directories of a block's RTL file lists, for gate level.

    gls_pkgs.py <list.f> [<list.f> ...] > gls_pkgs.f

At gate level the netlist replaces the RTL, but the testbench still imports the packages of the
block (soc_pkg, dma_pkg, ...) and the interfaces, and includes the headers of the include
directories. This prints the +incdir+ lines and the *_pkg.sv / *_intf.sv files of the lists, in
order and once each, following nested -f lists (rtl/rtl.f of soc_top has nothing else) and
expanding ${VAR} from the environment (PROJ_ROOT, PRIM_FLIST, exported by the Makefile).
"""
import os
import re
import sys


def expand(path, out, seen):
    path = os.path.expandvars(path)
    if path in seen:
        return
    seen.add(path)
    with open(path) as f:
        for raw in f:
            line = os.path.expandvars(raw.split("//", 1)[0].strip())
            if not line:
                continue
            if line.startswith("-f "):
                expand(line[3:].strip(), out, seen)
            elif line.startswith("+incdir+") or re.search(r"_(pkg|intf)\.sv$", line):
                if line not in out:
                    out.append(line)


def main():
    out, seen = [], set()
    for path in sys.argv[1:]:
        expand(path, out, seen)
    print("\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
