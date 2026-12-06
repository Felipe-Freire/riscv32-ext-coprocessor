// Configuration of the core environment: the program, the memory it lives in, the agents' settings
// and what the run found out (the tohost value).

class core_env_cfg extends uvm_object;

  // Program: the $readmemh image and the symbol table that `make sim SW=<program>` builds
  // (+HEX=, +SYM=). The same image goes into the agents' memory and into Spike.
  string           hex_path;
  string           sym_path;
  bit [31:0]       sym[string];

  mem_model        mem;
  bit [31:0]       boot_addr = 32'h8000_0000;

  // Addresses the environment watches on the data port (core_sw_monitor): tohost ends the run,
  // irq_ack acknowledges interrupt lines (sw/common/crt0.S). A riscv-dv program has no irq_ack.
  bit [31:0]       tohost_addr;
  bit              has_irq_ack;
  bit [31:0]       irq_ack_addr;

  ibus_agent_cfg   ibus_cfg;
  obi_agent_cfg    obi_cfg;
  irq_agent_cfg    irq_cfg;
  virtual rvfi_if  rvfi_vif;

  // Reference model (core_scoreboard)
  string           spike_isa   = "rv32i_zicsr";
  string           spike_trace = "";        // +SPIKE_TRACE=<file>: Spike's own commit log
  int unsigned     max_errors  = 10;        // mismatches reported before the run stops

  int unsigned     timeout     = 1000000;   // cycles, +TIMEOUT=

  // Results
  uvm_event        tohost_ev;
  bit [31:0]       tohost_value;

  `uvm_object_utils(core_env_cfg)

  function new(string name = "core_env_cfg");
    super.new(name);
    tohost_ev = new("tohost_ev");
  endfunction

  // nm output of scripts/sim/sim.mk: `<address> <type> <name>` per line.
  function void load_sym(string path);
    int        fd, code;
    bit [31:0] addr;
    string     kind, name;
    fd = $fopen(path, "r");
    if (fd == 0) `uvm_fatal("CFG", $sformatf("cannot read the symbol table %s", path))
    while (!$feof(fd)) begin
      code = $fscanf(fd, "%h %s %s\n", addr, kind, name);
      if (code != 3) break;
      sym[name] = addr;
    end
    $fclose(fd);
  endfunction

  function bit [31:0] symbol(string name);
    if (!sym.exists(name)) begin
      `uvm_fatal("CFG", $sformatf("no symbol %s in %s", name, sym_path))
    end
    return sym[name];
  endfunction

endclass
