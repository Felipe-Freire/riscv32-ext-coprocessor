// System coverage of the verification plan (cg_sys), one sample per run, at its end:
//   - which SoC program ran;
//   - completion mechanism (polling vs interrupt);
//   - watchdog fired, concurrent Core x DMA L2 traffic, jobs per run;
//   - DMA error handling, mid-run reset recovery, clock ratio profile (1:4..4:1),
//     external GPIO stimulus, multi-dimension back-to-back jobs, simultaneous MEIP + MTIP.
typedef enum int {
  ProgBoot,
  ProgMatmul,
  ProgWatchdog,
  ProgConcurrent,
  ProgFaults,
  ProgTimer,
  ProgGpio,
  ProgDmaErr,
  ProgDma3d,
  ProgDmaZeroLen,
  ProgBusStress,
  ProgIrqStress,
  ProgCopStress,
  ProgReset,
  ProgGpioExt,
  ProgL2Stress,
  ProgOther   // the generic programs of sw/tests
} top_prog_e;

typedef enum int {
  ClkProfFastExtreme,  // acc_period / sys_period <= 0.35 (~3x-4x faster)
  ClkProfFast,         // (0.35, 0.95)
  ClkProfEqual,        // [0.95, 1.05]
  ClkProfSlow,         // (1.05, 2.50)
  ClkProfSlowExtreme   // >= 2.50 (~3x-4x slower)
} top_clk_profile_e;

class top_coverage extends uvm_component;

  top_prog_e        prog;
  bit               irq_mode, watchdog, concurrent;
  bit               dma_err, reset_mid, gpio_ext, multi_dim, both_irq;
  top_clk_profile_e clk_prof;
  int unsigned      jobs;

  covergroup cg_sys;
    option.per_instance = 1;
    cp_prog:       coverpoint prog;
    cp_wait:       coverpoint irq_mode { bins polling = {0}; bins interrupt = {1}; }
    cp_watchdog:   coverpoint watchdog { bins fired = {1}; }
    cp_concurrent: coverpoint concurrent { bins l2_during_job = {1}; }
    cp_jobs:       coverpoint jobs { bins none = {0}; bins one = {1}; bins several = {[2:$]}; }
    cp_dma_err:    coverpoint dma_err { bins triggered = {1}; }
    cp_reset_mid:  coverpoint reset_mid { bins recovered = {1}; }
    cp_gpio_ext:   coverpoint gpio_ext { bins external_stim = {1}; }
    cp_multi_dim:  coverpoint multi_dim { bins varied_dims = {1}; }
    cp_both_irq:   coverpoint both_irq { bins simultaneous_irqs = {1}; }
    cp_clk_prof:   coverpoint clk_prof;
    x_matmul_wait: cross cp_prog, cp_wait {
      ignore_bins others = !binsof(cp_prog) intersect {ProgMatmul, ProgConcurrent};
    }
  endgroup

  `uvm_component_utils(top_coverage)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_sys = new();
    cg_sys.set_inst_name({get_full_name(), ".cg_sys"});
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
      "soc_dma_err":      return ProgDmaErr;
      "soc_dma_3d":       return ProgDma3d;
      "soc_dma_zero_len": return ProgDmaZeroLen;
      "soc_bus_stress":   return ProgBusStress;
      "soc_irq_stress": return ProgIrqStress;
      "soc_cop_stress": return ProgCopStress;
      "soc_reset":      return ProgReset;
      "soc_gpio_ext":   return ProgGpioExt;
      "soc_l2_bank_stress": return ProgL2Stress;
      default:          return ProgOther;
    endcase
  endfunction

  static function top_clk_profile_e clk_prof_of(real ratio);
    if (ratio <= 0.35)      return ClkProfFastExtreme;
    else if (ratio < 0.95)  return ClkProfFast;
    else if (ratio <= 1.05) return ClkProfEqual;
    else if (ratio < 2.50)  return ClkProfSlow;
    else                    return ClkProfSlowExtreme;
  endfunction

  function void sample(string name, bit irq_mode, bit watchdog, bit concurrent,
                       int unsigned jobs, bit dma_err = 1'b0, bit reset_mid = 1'b0,
                       bit gpio_ext = 1'b0, bit multi_dim = 1'b0, bit both_irq = 1'b0,
                       real clk_ratio = 1.0);
    this.prog       = prog_of(name);
    this.irq_mode   = irq_mode;
    this.watchdog   = watchdog;
    this.concurrent = concurrent;
    this.jobs       = jobs;
    this.dma_err    = dma_err;
    this.reset_mid  = reset_mid;
    this.gpio_ext   = gpio_ext;
    this.multi_dim  = multi_dim;
    this.both_irq   = both_irq;
    this.clk_prof   = clk_prof_of(clk_ratio);
    cg_sys.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COV", $sformatf("cg_sys %.1f %%", cg_sys.get_coverage()), UVM_LOW)
  endfunction

endclass
