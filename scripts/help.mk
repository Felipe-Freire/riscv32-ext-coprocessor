# Concise, topic-scoped CLI help (ANSI styling enabled automatically on interactive TTYs).
#   make help          compact overview (default goal)
#   make help-sim      simulation, regression, arch-test, GLS & coverage variables
#   make help-syn      synthesis, STA, PDK & OpenRAM variables
#   make help-sw       software build, Spike co-simulation & riscv-dv variables
#   make help-all      all sections together

.PHONY: help help-sim help-syn help-sw help-all

define _HELP_COLORS
  if [ -t 1 ]; then B='\033[1m'; C='\033[36m'; D='\033[2m'; Y='\033[33m'; R='\033[0m'; \
  else B=''; C=''; D=''; Y=''; R=''; fi
endef

help:
	@$(_HELP_COLORS); \
	printf "$${B}riscv32-ext-coprocessor$${R} — usage: $${C}make <target> [VAR=value ...]$${R}\n"; \
	printf "$${D}Blocks: $(BLOCKS)  |  Tech: $(strip $(TECH_NAME))$${R}\n\n"; \
	printf "$${Y}Simulation & Verification$${R}\n"; \
	printf "  $${C}%-16s$${R} %s\n" \
	  "sim"            "Run a directed TB (TB=), UVM test (UVM= TEST=) or program (SW=)" \
	  "gls"            "Gate-level simulation of TOP netlist (optional SDF=1)" \
	  "regress"        "Run regression for BLOCK= (TIER=unit|uvm|gls|arch|smoke; def: unit)" \
	  "arch-test"      "Build & run riscv-arch-test ACT4 suite (84 ELFs on rv32_core)" \
	  "arch-test-elfs" "Only build the riscv-arch-test ELFs -> build/arch-test/work/" \
	  "cov"            "Open IMC coverage DB (GUI by default; GUI=0 for CLI)" \
	  "cov-report"     "Print merged (BLOCK= TIER=) or single-run IMC summary" \
	  "sim-list"       "List available TBs, UVM tests, programs & regression lists"; \
	printf "\n$${Y}Synthesis & Timing$${R}\n"; \
	printf "  $${C}%-16s$${R} %s\n" \
	  "syn"            "Synthesize BLOCK (or TOP) with Genus -> build/syn/<top>/" \
	  "sta"            "Static timing analysis of TOP at CORNER -> build/sta/<top>/" \
	  "syn-list"       "List synthesizable blocks and modules" \
	  "freepdk45"      "Download FreePDK45/NanGate views -> lib/freepdk45/" \
	  "openram"        "Generate OpenRAM SRAM macros (~1 h) -> lib/openram45/" \
	  "openram-char"   "SPICE-characterize SRAM macros across corners (hours)"; \
	printf "\n$${Y}Software & Environment$${R}\n"; \
	printf "  $${C}%-16s$${R} %s\n" \
	  "sw"             "Build software program (SW=, PLATFORM=cosim|soc)" \
	  "bootrom"        "Regenerate Boot ROM words from sw/boot/boot.S" \
	  "venv"           "Create .venv Python & conda EDA tools (ngspice, KLayout, Verilator)" \
	  "riscv-tools"    "Install GCC 15, Spike, mise/udb & Sail -> .venv/riscv/" \
	  "clean"          "Remove build/ (keeps .venv/ and lib/)"; \
	printf "\n$${Y}Quick Examples$${R}\n"; \
	printf "  $${D}# Activate shell env once per terminal:$${R}  source scripts/env.sh\n"; \
	printf "  make regress BLOCK=dma JOBS=8                 $${D}# unit tier of one block (default)$${R}\n"; \
	printf "  make regress BLOCK=top TIER=smoke JOBS=8      $${D}# fast @smoke sanity of one block$${R}\n"; \
	printf "  make regress BLOCK=core TIER=uvm COV=1 JOBS=8 $${D}# core UVM + arch-test (1 IMC DB)$${R}\n"; \
	printf "  make regress BLOCK=core TIER=arch JOBS=8      $${D}# standalone riscv-arch-test$${R}\n"; \
	printf "  make cov-report BLOCK=core TIER=uvm           $${D}# view merged IMC summary$${R}\n"; \
	printf "\n$${D}Detailed variables: make help-sim | make help-syn | make help-sw | make help-all$${R}\n"

help-sim:
	@$(_HELP_COLORS); \
	printf "\n$${Y}Simulation, Regression & Coverage Variables$${R}\n"; \
	printf "  $${C}%-18s$${R} %s\n" \
	  "SIM"            "Simulator: xrun (default) or verilator (directed/arch-test only)" \
	  "TB"             "Directed testbench verif/unit/<block>/<TB>.sv" \
	  "UVM, TEST"      "UVM environment verif/uvm/<UVM>/ and test class" \
	  "SEED"           "Random seed (default: 1; 'random' allowed in manual sim only)" \
	  "TAG"            "Optional run-directory / covtest tag to avoid collisions" \
	  "VERBOSITY"      "UVM verbosity (default: UVM_MEDIUM)" \
	  "PLUSARGS"       "Extra simulator plusargs, e.g. PLUSARGS=\"+JOBS=10 +BIG_K\"" \
	  "WAVES=1 / GUI=1" "Dump waves.shm / launch SimVision GUI" \
	  "XRUN_OPTS"      "Extra options passed directly to xrun" \
	  "GLS=1 / SDF=1"  "Gate-level netlist simulation and SDF back-annotation" \
	  "SDF_FILE"       "SDF path (default: build/syn/<top>/outputs/<top>.sdf)" \
	  "CELL_MODELS"    "Standard-cell Verilog models (default: from TECH kit)" \
	  "BLOCK"          "Target block (required for regress): $(BLOCKS)" \
	  "TIER"           "unit (default), uvm, gls, arch (core), smoke (virtual @smoke)" \
	  "TAGS"           "Filter .list entries by tag, e.g. TAGS=rdv or TAGS=cosim,tb" \
	  "LIST"           "Explicit .list file(s) overriding BLOCK=/TIER=" \
	  "JOBS"           "Parallel runs (default: 1)" \
	  "COV=1"          "Collect coverage & merge into build/cov/<sim>/<block>/<tier>/" \
	  "COV_FILE"       "Override .ccf file (default: verif/uvm/<block>/<block>.ccf)" \
	  "COV_DB"         "Explicit IMC database path for cov / cov-report" \
	  "COV_REFINE"     "Optional manual .vRefine file (disabled by default)" \
	  "IMC"            "Cadence IMC executable (default: imc)" \
	  "ACT_EXTENSIONS" "ACT4 suites to include, e.g. I,Zicsr (default: all supported)" \
	  "ACT_EXCLUDE"    "ACT4 suites to exclude, e.g. InterruptsSm" \
	  "ACT_TIMEOUT"    "ACT4 cycle timeout per test (default: 2000000)"

help-syn:
	@$(_HELP_COLORS); \
	printf "\n$${Y}Synthesis, STA & Technology Variables$${R}\n"; \
	printf "  $${C}%-18s$${R} %s\n" \
	  "BLOCK"          "$(BLOCKS) (default: core)" \
	  "TOP"            "Top module (default: block top; see make syn-list)" \
	  "CLK_PERIOD"     "clk_i period in ns (default: 10)" \
	  "ACC_CLK_PERIOD" "clk_acc_i period for coproc_top in ns (default: CLK_PERIOD)" \
	  "PARAMS"         "Top parameters at elaboration, e.g. PARAMS=\"Dim=16 CDataWidth=128\"" \
	  "SYN_TAG"        "Run dir suffix: build/syn/<top>_<tag>/ (also read by sta and gls)" \
	  "EFFORT"         "Synthesis effort: low, medium (default), high" \
	  "CLOCK_GATING"   "1 inserts clock-gating cells (default), 0 keeps enable muxes" \
	  "TECH"           "freepdk45 (default) or gpdk045" \
	  "CORNER"         "freepdk45: typical (default), slow, fast" \
	  "VT / RC_CORNER" "gpdk045 threshold (svt/lvt/hvt) and RC corner" \
	  "MEM_TECH"       "generic (default for sim) or openram45 (default for syn/sta/gls)" \
	  "MACROS"         "OpenRAM macros to generate (default: $(OPENRAM45_MACROS))" \
	  "LIBS= LEFS="    "Leave empty for Genus tutorial library (no physical views)"

help-sw:
	@$(_HELP_COLORS); \
	printf "\n$${Y}Software, Co-Simulation & riscv-dv Variables$${R}\n"; \
	printf "  $${C}%-18s$${R} %s\n" \
	  "PLATFORM"       "cosim (flat RAM at 0x8000_0000, default) or soc (soc_top)" \
	  "SW"             "Program sw/tests/<SW>, random<seed>, or rdv-<test>-<seed>" \
	  "PROG"           "Program loaded on UVM=top (PLATFORM=soc)" \
	  "RANDOM_COUNT"   "Instructions for random<seed> (default: 2000)" \
	  "RDV_OPTS"       "Extra riscv-dv plusargs, e.g. RDV_OPTS=+instr_cnt=2000" \
	  "RISCV"          "RISC-V toolchain prefix (default: .venv/riscv)" \
	  "RISCV_PREFIX"   "GCC triple prefix (default: riscv64-unknown-elf-)" \
	  "COSIM_TIMEOUT"  "Cycle timeout before giving up (default: 1000000)" \
	  "COSIM_GNT_WAIT" "Data port grant wait cycles (default: 0)" \
	  "COSIM_RSP_WAIT" "Data port response wait cycles (default: 0)" \
	  "COSIM_WAIT_SEED" "Nonzero enables pseudo-random waits up to maxima (default: 0)"

help-all: help help-sim help-syn help-sw
