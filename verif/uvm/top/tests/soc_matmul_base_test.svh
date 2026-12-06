// The matrix tests: the test picks M, N, K and the data of A and B (one value in four from the
// extremes -128, 127, 0, -1), writes them into the L2 buffers in the coprocessor layout and the
// parameters into .args, and checks C in L2 at the end against its own reference: end to end, on
// top of the C stream the coprocessor scoreboard checks against the model.
//
// +M=, +N=, +K= fix the dimensions; otherwise random multiples of 8 up to +MAX_DIM (default 32;
// 88 is the largest square the buffers take). +JOBS=<n> runs n jobs back to back on the same A
// and B (soc_matmul only).
class soc_matmul_base_test extends top_base_test;

  int unsigned m, n, k, jobs = 1, seed;
  bit          irq_mode;
  byte         a[], b[];   // row-major M x K, K x N

  `uvm_component_utils(soc_matmul_base_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Random dimensions within the buffers: A M*K <= 16 KiB, B K*N <= 16 KiB, C 4*M*N <= 32 KiB.
  function void pick_dims(int unsigned min_m = 8);
    int unsigned max_dim;
    if (!$value$plusargs("MAX_DIM=%d", max_dim)) max_dim = 32;
    max_dim = (max_dim / 8) * 8;
    if (max_dim < min_m) max_dim = min_m;
    do begin
      m = $urandom_range(max_dim / 8, min_m / 8) * 8;
      n = $urandom_range(max_dim / 8, 1) * 8;
      k = $urandom_range(max_dim / 8, 1) * 8;
    end while (m * k > 16384 || k * n > 16384 || 4 * m * n > 32768);
    void'($value$plusargs("M=%d", m));
    void'($value$plusargs("N=%d", n));
    void'($value$plusargs("K=%d", k));
    if (!$value$plusargs("JOBS=%d", jobs)) jobs = 1;
    seed = $urandom();
  endfunction

  function byte rand_elem();
    byte extremes[4] = '{-128, 127, 0, -1};
    return ($urandom_range(3) == 0) ? extremes[$urandom_range(3)] : byte'($urandom());
  endfunction

  // A and B into the L2 buffers (rtl/coproc/README.md#matrix-layout).
  function void write_matrices();
    a = new[m * k];
    b = new[k * n];
    foreach (a[i]) a[i] = rand_elem();
    foreach (b[i]) b[i] = rand_elem();
    for (int i = 0; i < m; i++) begin
      for (int kk = 0; kk < k; kk++) begin
        cfg.l2.write_byte(32'h2000_0000 + 8 * k * (i / 8) + 8 * kk + i % 8, a[i * k + kk]);
      end
    end
    for (int kk = 0; kk < k; kk++) begin
      for (int j = 0; j < n; j++) begin
        cfg.l2.write_byte(32'h2000_4000 + 8 * k * (j / 8) + 8 * kk + j % 8, b[kk * n + j]);
      end
    end
    // C starts as a pattern no result is likely to be, so a word never written shows.
    for (int w = 0; w < m * n; w++) cfg.l2.write_word(32'h2000_8000 + 4 * w, 32'hDEAD_BEEF);
  endfunction

  // C in L2 against the reference.
  function void check_c();
    int unsigned bad = 0;
    for (int i = 0; i < m; i++) begin
      for (int j = 0; j < n; j++) begin
        int        acc = 0;
        bit [31:0] got;
        for (int kk = 0; kk < k; kk++) acc += int'(a[i * k + kk]) * int'(b[kk * n + j]);
        got = l2_read_word(32'h2000_8000 + 256 * ((i / 8) * (n / 8) + j / 8) +
                           4 * (8 * (i % 8) + j % 8));
        if (got !== acc && bad++ < 10) begin
          `uvm_error("MATMUL", $sformatf("C[%0d][%0d] in L2 = %0d, expected %0d", i, j,
                                         $signed(got), acc))
        end
      end
    end
    if (bad != 0) `uvm_error("MATMUL", $sformatf("%0d of %0d words of C wrong", bad, m * n))
    else `uvm_info("MATMUL", $sformatf("C (%0d x %0d, K = %0d) in L2 matches", m, n, k), UVM_LOW)
  endfunction

  function void check_jobs(int unsigned expected);
    if (cfg.gls) return;   // the coprocessor scoreboard is not there at gate level
    if (env.cop_scb.jobs != expected) begin
      `uvm_error("MATMUL", $sformatf("%0d jobs checked by the coprocessor scoreboard, expected %0d",
                                     env.cop_scb.jobs, expected))
    end
  endfunction

endclass
