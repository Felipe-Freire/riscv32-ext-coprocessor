// System coverage of the verification plan (cg_sys), one sample per run, at its end: the program,
// how it waited for the job (polling, interrupt), whether the timer fired as a watchdog, and
// whether the core used the L2 while a job ran.
typedef enum int {
  ProgBoot,
  ProgMatmul,
  ProgWatchdog,
  ProgConcurrent,
  ProgFaults,
  ProgTimer,
  ProgGpio,
  ProgOther   // the generic programs of sw/tests
} top_prog_e;

class top_coverage extends uvm_component;

  top_prog_e   prog;
  bit          irq_mode, watchdog, concurrent;
  int unsigned jobs;

  covergroup cg_sys;
    cp_prog:       coverpoint prog;
    cp_wait:       coverpoint irq_mode { bins polling = {0}; bins interrupt = {1}; }
    cp_watchdog:   coverpoint watchdog { bins fired = {1}; }
    cp_concurrent: coverpoint concurrent { bins l2_during_job = {1}; }
    cp_jobs:       coverpoint jobs { bins none = {0}; bins one = {1}; bins several = {[2:$]}; }
    x_matmul_wait: cross cp_prog, cp_wait {
      ignore_bins others = !binsof(cp_prog) intersect {ProgMatmul, ProgConcurrent};
    }
  endgroup

  `uvm_component_utils(top_coverage)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_sys = new();
  endfunction

  static function top_prog_e prog_of(string name);
    case (name)
      "soc_boot":       return ProgBoot;
      "soc_matmul":     return ProgMatmul;
      "soc_watchdog":   return ProgWatchdog;
      "soc_concurrent": return ProgConcurrent;
      "soc_faults":     return ProgFaults;
      "soc_timer":      return ProgTimer;
      "soc_gpio":       return ProgGpio;
      default:          return ProgOther;
    endcase
  endfunction

  function void sample(string name, bit irq_mode, bit watchdog, bit concurrent,
                       int unsigned jobs);
    this.prog       = prog_of(name);
    this.irq_mode   = irq_mode;
    this.watchdog   = watchdog;
    this.concurrent = concurrent;
    this.jobs       = jobs;
    cg_sys.sample();
  endfunction

endclass
