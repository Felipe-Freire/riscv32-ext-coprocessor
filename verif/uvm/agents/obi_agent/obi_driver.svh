// OBI responder (subordinate), backed by mem_model. Each new request takes an obi_item from the
// sequencer, whose gnt_delay, rsp_delay and err decide how this access is answered.
//
// Timing, per clock cycle:
//   * at the rising edge: the handshake of the cycle that ends (req and gnt both high) performs the
//     access in the memory, then a response that is due is driven for the coming cycle, so with
//     no delay the response follows the grant by one cycle;
//   * at the falling edge, once req has settled: a request is granted when its wait is over and no
//     response is owed except the one being delivered this cycle.
// With zero delays this is the D-TCM of the specification: granted in the cycle of the request,
// answered in the next one. An access outside the memory, or one the item marks with err, gets an
// error response and changes nothing.

class obi_driver extends uvm_driver #(obi_item);

  obi_agent_cfg cfg;

  int unsigned  n_reads, n_writes, n_errors;

  `uvm_component_utils(obi_driver)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    virtual obi_if vif = cfg.vif;
    obi_item       cur;            // request waiting for its grant
    obi_item       pend;           // granted, response owed
    int unsigned   gnt_cnt, rsp_cnt;

    vif.gnt    <= 1'b0;
    vif.rvalid <= 1'b0;
    vif.rdata  <= '0;
    vif.err    <= 1'b0;

    forever begin
      @(posedge vif.clk_i);
      if (!vif.rst_ni) begin
        cur  = null;
        pend = null;
        vif.gnt    <= 1'b0;
        vif.rvalid <= 1'b0;
        continue;
      end

      // Handshake of the cycle that just ended
      if (cur != null && vif.gnt && vif.req) begin
        access(cur);
        pend    = cur;
        rsp_cnt = cur.rsp_delay;
        cur     = null;
      end
      // Response for the coming cycle
      if (pend != null && rsp_cnt == 0) begin
        vif.rvalid <= 1'b1;
        vif.rdata  <= pend.rsp_err ? 32'hDEAD_BEEF : pend.rdata;
        vif.err    <= pend.rsp_err;
        pend = null;
      end else begin
        vif.rvalid <= 1'b0;
        vif.rdata  <= 32'hDEAD_BEEF;   // valid only with rvalid
        vif.err    <= 1'b0;
        if (pend != null) rsp_cnt--;
      end

      vif.gnt <= 1'b0;

      @(negedge vif.clk_i);
      if (!vif.rst_ni) continue;
      if (cur == null && vif.req && pend == null) begin
        seq_item_port.get(cur);
        cur.addr  = vif.addr;
        cur.we    = vif.we;
        cur.be    = vif.be;
        cur.wdata = vif.wdata;
        gnt_cnt   = cur.gnt_delay;
      end
      if (cur != null) begin
        if (gnt_cnt == 0) vif.gnt <= 1'b1;
        else              gnt_cnt--;
      end
    end
  endtask

  // The memory is read and written at the grant, as a real memory latches the request.
  protected function void access(obi_item it);
    it.rsp_err = it.err || !cfg.mem.in_range(it.addr);
    it.rdata   = cfg.mem.read_word(it.addr);
    if (it.we && !it.rsp_err) cfg.mem.write_word(it.addr, it.wdata, it.be);
    if (it.we) n_writes++;
    else       n_reads++;
    if (it.rsp_err) n_errors++;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("OBI", $sformatf("%0d reads, %0d writes, %0d error responses", n_reads, n_writes,
                               n_errors), UVM_LOW)
  endfunction

endclass
