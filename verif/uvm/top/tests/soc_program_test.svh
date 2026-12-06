// Any program of sw/tests on the SoC (G7): PROG=<name>, default sum. It must end with code 0.
class soc_program_test extends top_base_test;

  `uvm_component_utils(soc_program_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

endclass
