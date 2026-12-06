#!/usr/bin/env bash
# Project shell environment activation. Source it from any directory:
#   source scripts/env.sh
#
# Exports PROJ_ROOT, activates .venv (when built via `make venv`), and appends .venv/eda/bin
# (ngspice, KLayout, Verilator) and .venv/riscv/bin (GCC, Spike, Sail, mise) at the end of PATH
# so conda's own python3 never shadows the system or .venv interpreter.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "env.sh: source this script instead of executing it: source scripts/env.sh" >&2
  exit 1
fi

export PROJ_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "PROJ_ROOT=${PROJ_ROOT}"

if [ -f "${PROJ_ROOT}/.venv/bin/activate" ]; then
  # shellcheck disable=SC1091
  source "${PROJ_ROOT}/.venv/bin/activate"
  echo "Python environment: ${PROJ_ROOT}/.venv ($(python3 --version))"
else
  echo "No Python environment yet: run make venv"
fi

_append_path() {
  local dir="$1" label="$2"
  if [ -d "${dir}" ]; then
    case ":${PATH}:" in
      *":${dir}:"*) ;;
      *) export PATH="${PATH}:${dir}" ;;
    esac
    echo "${label}: ${dir}"
  fi
}

_append_path "${PROJ_ROOT}/.venv/eda/bin"   "EDA tools (ngspice, klayout, verilator)"
_append_path "${PROJ_ROOT}/.venv/riscv/bin" "RISC-V tools (gcc, spike, sail, mise)"
unset -f _append_path
