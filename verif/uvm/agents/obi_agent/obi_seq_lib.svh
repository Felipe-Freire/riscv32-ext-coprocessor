// Responder sequences: an endless stream of obi_item, one per access, that sets how the memory
// answers. Start one on the agent's sequencer for the whole run (fork ... join_none).

// Random grant and response delays, and optional error responses. With the default knobs it is
// the zero-wait D-TCM.
class obi_rsp_seq extends uvm_sequence #(obi_item);

  int unsigned gnt_max      = 0;     // grant delay 0..gnt_max cycles
  int unsigned rsp_max      = 0;     // extra response delay 0..rsp_max cycles
  int unsigned zero_pct     = 50;    // share of accesses that get no delay at all, in percent
  int unsigned err_permille = 0;     // error responses per thousand accesses

  `uvm_object_utils(obi_rsp_seq)

  function new(string name = "obi_rsp_seq");
    super.new(name);
  endfunction

  task body();
    forever begin
      obi_item it = obi_item::type_id::create("it");
      bit      fast = $urandom_range(99) < zero_pct;
      bit      err  = $urandom_range(999) < err_permille;
      start_item(it);
      // Soft defaults (gnt_delay == 0, rsp_delay == 0) satisfy <= and would force zero wait states.
      it.c_default.constraint_mode(0);
      if (!it.randomize() with {
            gnt_delay <= (fast ? 0 : gnt_max);
            rsp_delay <= (fast ? 0 : rsp_max);
            err       == local::err;
          }) begin
        `uvm_fatal("SEQ", "obi_item randomization failed")
      end
      finish_item(it);
    end
  endtask

endclass
