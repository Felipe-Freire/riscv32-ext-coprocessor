#!/usr/bin/env bash
# Build and install Spike (vendor/riscv-isa-sim), the RISC-V ISA simulator used as
# reference model, a bare-metal RISC-V GCC if none is installed, the Python environment of
# riscv-dv (vendor/riscv-dv, the random program generator) in .venv, and what the
# riscv-arch-test framework (vendor/riscv-arch-test) needs: mise (which brings uv, Ruby and
# Bundler for the UDB gem) and the Sail reference model. Run it from any directory:
#
#   ./scripts/install_riscv_tools.sh [--prefix DIR] [--jobs N] [--skip-deps] [--conda] [--clean]
#
# Installs into $RISCV (default: .venv/riscv, which `make clean` keeps). Debian/Ubuntu (apt) and
# RHEL/Rocky/Fedora (dnf) install the build dependencies of Spike as system packages. --conda takes
# them from the conda environment of the project instead (.venv/eda, eda-tools.yml: Boost and dtc),
# with no root at all: `make riscv-tools` runs it that way. The Makefile finds .venv/riscv by
# itself; for another prefix, put it on the PATH with
#   export RISCV=<prefix>
#   export PATH="$RISCV/bin:$PATH"

set -euo pipefail

PROJ_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SPIKE_SRC="${PROJ_ROOT}/vendor/riscv-isa-sim"
BUILD_DIR="${PROJ_ROOT}/build/spike"

PREFIX="${RISCV:-${PROJ_ROOT}/.venv/riscv}"
JOBS="$(nproc 2>/dev/null || echo 4)"
SKIP_DEPS=0
CONDA=0
EDA="${PROJ_ROOT}/.venv/eda"
CLEAN=0

APT_PACKAGES=(build-essential device-tree-compiler libboost-regex-dev libboost-system-dev gcc-riscv64-unknown-elf picolibc-riscv64-unknown-elf)
# RHEL has no bare-metal RISC-V GCC package (EPEL's gcc-riscv64-linux-gnu has no rv32 libgcc), so
# the toolchain comes from the xPack prebuilt binaries instead, see step 3.
DNF_PACKAGES=(gcc-c++ make dtc boost-devel xz curl tar python3)

# xPack riscv-none-elf-gcc: bare-metal, rv32i/ilp32 multilib included, installs without root.
# GCC 15 is the oldest the riscv-arch-test framework accepts.
XPACK_VERSION="15.2.0-1"
GCC_MIN_MAJOR=15
XPACK_NAME="xpack-riscv-none-elf-gcc-${XPACK_VERSION}"
XPACK_URL="https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/download/v${XPACK_VERSION}/${XPACK_NAME}-linux-x64.tar.gz"

# riscv-arch-test framework tools, see step 5. Versions and checksums are pinned: mise is a single
# static binary, and Sail 0.16 is the model version the framework supports.
MISE_VERSION="2026.11.2"
SAIL_VERSION="0.16"
case "$(uname -m)" in
  x86_64)
    MISE_ARCH="x64"
    MISE_SHA256="62cad463c1413f05398ca339168a8f655120b6f0b0b8adce3bc6758bafaf0602"
    SAIL_ARCH="x86_64"
    SAIL_SHA256="f9bb8a32b8f3eddbdf69b3a29d96dff4ba1e77f45877165e0478418367da6bee" ;;
  aarch64|arm64)
    MISE_ARCH="arm64"
    MISE_SHA256="18bf3ac02033c2a50b772b411e35528cd1888386b4316895fcae626db6ad96f3"
    SAIL_ARCH="aarch64"
    SAIL_SHA256="92163c1b02b416ae6a031283e0b2085674daed5dfa2d79b1c929ef23da51da73" ;;
  *)
    MISE_ARCH=""; SAIL_ARCH="" ;;
esac
MISE_URL="https://github.com/jdx/mise/releases/download/v${MISE_VERSION}/mise-v${MISE_VERSION}-linux-${MISE_ARCH}"
SAIL_URL="https://github.com/riscv/sail-riscv/releases/download/${SAIL_VERSION}/sail-riscv-Linux-${SAIL_ARCH}.tar.gz"
ACT_SRC="${PROJ_ROOT}/vendor/riscv-arch-test"

die()  { echo "install_riscv_tools.sh: $*" >&2; exit 1; }
info() { echo "==> $*"; }

# Download $1 to $2 and check it against the SHA-256 $3.
fetch_checked() {
  curl -fL --retry 3 -o "$2" "$1"
  local actual
  actual="$(sha256sum "$2" | awk '{ print $1 }')"
  [[ "${actual}" == "$3" ]] || { rm -f "$2"; die "$1: checksum mismatch (expected '$3', got '${actual}')"; }
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix)    [[ $# -ge 2 ]] || die "--prefix needs a directory"; PREFIX="$2"; shift 2 ;;
    --prefix=*)  PREFIX="${1#*=}"; shift ;;
    --jobs|-j)   [[ $# -ge 2 ]] || die "--jobs needs a number"; JOBS="$2"; shift 2 ;;
    --jobs=*)    JOBS="${1#*=}"; shift ;;
    --skip-deps) SKIP_DEPS=1; shift ;;
    --conda)     CONDA=1; SKIP_DEPS=1; shift ;;
    --clean)     CLEAN=1; shift ;;
    -h|--help)   sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 0 ;;
    *)           die "unknown option: $1 (see --help)" ;;
  esac
done

# Root can apt-get and install directly; anyone else needs sudo for those two steps.
if [[ "$(id -u)" -eq 0 ]]; then
  SUDO=()
elif command -v sudo >/dev/null 2>&1; then
  SUDO=(sudo)
else
  SUDO=()
  info "sudo not found: apt-get and 'make install' will run as $(id -un)"
fi

# --- 1. Submodules -----------------------------------------------------------
# Only what this project builds against. riscv-gnu-toolchain is deliberately NOT recursed
# into: its nested submodules are GCC's test harness (dejagnu, from savannah.gnu.org, which
# is unreliable and regularly returns HTTP 500) and are needed only to build GCC from source.
# The toolchain comes from apt instead, see APT_PACKAGES above.
info "Fetching submodules"
git -C "${PROJ_ROOT}" submodule update --init \
  vendor/axi vendor/common_cells vendor/riscv-arch-test vendor/riscv-dv
# Spike needs its own berkeley-softfloat-3, so this one is recursive.
git -C "${PROJ_ROOT}" submodule update --init --recursive vendor/riscv-isa-sim

[[ -f "${SPIKE_SRC}/configure" ]] || die "${SPIKE_SRC}/configure missing: submodule checkout failed"

# --- 2. Dependencies ---------------------------------------------------------
if [[ "${CONDA}" -eq 1 ]]; then
  # Boost and dtc from the conda environment of the project, which `make venv` builds.
  [[ -f "${EDA}/include/boost/version.hpp" && -x "${EDA}/bin/dtc" ]] \
    || make -C "${PROJ_ROOT}" --no-print-directory "${EDA}/.eda-tools"
  [[ -f "${EDA}/include/boost/version.hpp" && -x "${EDA}/bin/dtc" ]] \
    || die "no Boost or dtc in ${EDA}: check eda-tools.yml"
  info "Dependencies from ${EDA} (--conda)"
elif [[ "${SKIP_DEPS}" -eq 1 ]]; then
  info "Skipping dependency install (--skip-deps)"
elif command -v apt-get >/dev/null 2>&1; then
  missing=()
  for pkg in "${APT_PACKAGES[@]}"; do
    dpkg -s "${pkg}" >/dev/null 2>&1 || missing+=("${pkg}")
  done
  if [[ "${#missing[@]}" -eq 0 ]]; then
    info "Dependencies already installed"
  else
    info "Installing: ${missing[*]}"
    "${SUDO[@]}" apt-get update
    "${SUDO[@]}" apt-get install -y "${missing[@]}"
  fi
elif command -v dnf >/dev/null 2>&1; then
  packages=("${DNF_PACKAGES[@]}")
  # The verilator package alone cannot build anything: its include/ is in verilator-devel.
  rpm -q verilator >/dev/null 2>&1 && packages+=(verilator-devel)
  missing=()
  for pkg in "${packages[@]}"; do
    rpm -q "${pkg}" >/dev/null 2>&1 || missing+=("${pkg}")
  done
  if [[ "${#missing[@]}" -eq 0 ]]; then
    info "Dependencies already installed"
  else
    info "Installing: ${missing[*]}"
    # dtc and boost-devel are in AppStream; verilator-devel needs EPEL, which is optional here.
    "${SUDO[@]}" dnf install -y "${missing[@]}"
  fi
else
  info "Neither apt-get nor dnf found: install a C++17 compiler, make, dtc and Boost yourself"
fi

# --- 3. Bare-metal RISC-V GCC ------------------------------------------------
# sw/sw.mk calls riscv64-unknown-elf-gcc, from the PATH or from ${PREFIX}/bin. Without one of at
# least GCC ${GCC_MIN_MAJOR}, the xPack riscv-none-elf-gcc is unpacked into ${PREFIX} and linked
# under the riscv64-unknown-elf- names, so the Makefile and the arch-test scripts work unchanged.
# An older GCC elsewhere on the PATH (the distribution package) then has to come after
# ${PREFIX}/bin, as the closing message says.
gcc_major() { "$1" -dumpversion 2>/dev/null | cut -d. -f1; }
gcc_ok() { [[ -x "$1" ]] && [[ "$(gcc_major "$1")" -ge "${GCC_MIN_MAJOR}" ]] 2>/dev/null; }

if gcc_ok "${PREFIX}/bin/riscv64-unknown-elf-gcc"; then
  info "RISC-V GCC: ${PREFIX}/bin/riscv64-unknown-elf-gcc"
elif gcc_ok "$(command -v riscv64-unknown-elf-gcc 2>/dev/null)"; then
  info "RISC-V GCC: $(command -v riscv64-unknown-elf-gcc)"
else
  info "Installing ${XPACK_NAME} into ${PREFIX} (no RISC-V GCC ${GCC_MIN_MAJOR} or later found)"
  mkdir -p "${PREFIX}/bin" "${BUILD_DIR}"
  tarball="${BUILD_DIR}/${XPACK_NAME}.tar.gz"
  curl -fL --retry 3 -o "${tarball}" "${XPACK_URL}"
  expected="$(curl -fsL "${XPACK_URL}.sha" | awk '{ print $1 }')"
  actual="$(sha256sum "${tarball}" | awk '{ print $1 }')"
  [[ -n "${expected}" && "${expected}" == "${actual}" ]] \
    || die "${XPACK_NAME}: checksum mismatch (expected '${expected}', got '${actual}')"
  tar -xzf "${tarball}" -C "${PREFIX}"
  rm -f "${tarball}"
  for tool in "${PREFIX}/${XPACK_NAME}/bin/riscv-none-elf-"*; do
    ln -sf "${tool}" "${PREFIX}/bin/riscv64-unknown-elf-${tool##*/riscv-none-elf-}"
  done
  "${PREFIX}/bin/riscv64-unknown-elf-gcc" --version | head -1
fi

# --- 4. Python packages for riscv-dv ---------------------------------------
# What the generator step of riscv-dv needs (PyYAML; bitstring for its CSR test) is in
# requirements.txt, so it lives in the project venv, .venv, with everything else.
VENV="${PROJ_ROOT}/.venv"
if "${VENV}/bin/python3" -c "import yaml, bitstring" >/dev/null 2>&1; then
  info "riscv-dv Python packages: ${VENV}"
else
  info "Installing the Python packages of requirements.txt in ${VENV}"
  make -C "${PROJ_ROOT}" --no-print-directory "${VENV}/.requirements"
fi

# --- 5. riscv-arch-test framework: mise (uv, Ruby, Bundler) and Sail ---------
# The framework (verif/arch-test/README.md) is a uv workspace that also calls the UDB Ruby gem,
# and it computes each test's expected signature with the Sail model. Everything goes into
# ${PREFIX}; mise keeps its tools under ~/.local/share/mise and is never activated in a shell rc.
[[ -n "${MISE_ARCH}" ]] || die "no prebuilt mise or Sail for $(uname -m)"
mkdir -p "${PREFIX}/bin" "${BUILD_DIR}"

if command -v mise >/dev/null 2>&1; then
  MISE="$(command -v mise)"
elif [[ -x "${PREFIX}/bin/mise" ]]; then
  MISE="${PREFIX}/bin/mise"
else
  info "Installing mise ${MISE_VERSION} into ${PREFIX}/bin"
  fetch_checked "${MISE_URL}" "${PREFIX}/bin/mise" "${MISE_SHA256}"
  chmod +x "${PREFIX}/bin/mise"
  MISE="${PREFIX}/bin/mise"
fi
info "mise: ${MISE} ($("${MISE}" --version | head -1))"

# The submodule's .mise.toml pins uv, Ruby and Bundler. Trusting it is what `mise trust` would ask
# interactively on the first `make` in the submodule.
info "Installing the riscv-arch-test tools (uv, Ruby, Bundler) with mise"
(
  cd "${ACT_SRC}"
  export MISE_YES=1
  "${MISE}" trust "${ACT_SRC}/.mise.toml"
  "${MISE}" install
  # Fetch the Python packages and the UDB gem now, so the first `make` needs no network.
  "${MISE}" exec -- uv sync --locked
  "${MISE}" exec -- bundle install --gemfile "${ACT_SRC}/framework/src/act/data/Gemfile"
)

if command -v sail_riscv_sim >/dev/null 2>&1; then
  info "Sail: $(command -v sail_riscv_sim)"
elif [[ -x "${PREFIX}/bin/sail_riscv_sim" ]]; then
  info "Sail: ${PREFIX}/bin/sail_riscv_sim"
else
  info "Installing Sail ${SAIL_VERSION} into ${PREFIX}"
  tarball="${BUILD_DIR}/sail-riscv-${SAIL_VERSION}.tar.gz"
  fetch_checked "${SAIL_URL}" "${tarball}" "${SAIL_SHA256}"
  sail_dir="${PREFIX}/sail-riscv-${SAIL_VERSION}"
  rm -rf "${sail_dir}" && mkdir -p "${sail_dir}"
  tar -xzf "${tarball}" -C "${sail_dir}" --strip-components=1
  rm -f "${tarball}"
  ln -sf "${sail_dir}/bin/sail_riscv_sim" "${PREFIX}/bin/sail_riscv_sim"
  "${PREFIX}/bin/sail_riscv_sim" --version | head -1
fi

# --- 6. Configure and build Spike (out of tree, under build/) ----------------
if [[ "${CLEAN}" -eq 1 ]]; then
  info "Removing ${BUILD_DIR}"
  rm -rf "${BUILD_DIR}"
fi

mkdir -p "${BUILD_DIR}"
cd "${BUILD_DIR}"

if [[ ! -f Makefile ]]; then
  info "Configuring with --prefix=${PREFIX}"
  if [[ "${CONDA}" -eq 1 ]]; then
    # Boost of the conda environment, found at run time through the rpath; its dtc first on PATH.
    PATH="${EDA}/bin:${PATH}" "${SPIKE_SRC}/configure" --prefix="${PREFIX}" \
      --with-boost="${EDA}" --with-boost-libdir="${EDA}/lib" \
      CPPFLAGS="-I${EDA}/include" LDFLAGS="-L${EDA}/lib -Wl,-rpath,${EDA}/lib"
  else
    "${SPIKE_SRC}/configure" --prefix="${PREFIX}"
  fi
else
  info "Reusing existing configuration in ${BUILD_DIR} (--clean to reconfigure)"
fi

info "Building with ${JOBS} jobs"
make "-j${JOBS}"

# --- 7. Install --------------------------------------------------------------
# Only ask for sudo when the prefix is not writable by the current user.
install_sudo=("${SUDO[@]}")
mkdir -p "${PREFIX}" 2>/dev/null || true
if [[ -w "${PREFIX}" ]]; then
  install_sudo=()
fi

info "Installing into ${PREFIX}"
"${install_sudo[@]}" make install
# Spike runs dtc to build its device tree: next to it, the Makefile finds both on ${PREFIX}/bin.
if [[ "${CONDA}" -eq 1 ]]; then
  ln -sf "${EDA}/bin/dtc" "${PREFIX}/bin/dtc"
fi

cat <<EOF

Installed in ${PREFIX}/bin: spike, mise, sail_riscv_sim (and the RISC-V GCC if it was missing).
Add them to your environment with:

  export RISCV="${PREFIX}"
  export PATH="\$RISCV/bin:\$PATH"
EOF
