// The data memories of soc_top against a shadow (BUS-06): the D-TCM, seen on its port of the core
// demux, and the L2, seen on the two bank ports, where the core bridge and the DMA arrive after the
// crossbar. The shadow starts from the loaded images and takes every write as the memory took it
// (byte enables, WSTRB); every read is checked against it, byte by byte where the shadow knows the
// byte. At the end the whole contents of the D-TCM and the L2 are read through the backdoor and
// compared too, so a write that reached the wrong row, or none, shows even if nothing read it.
`uvm_analysis_imp_decl(_dtcm)
`uvm_analysis_imp_decl(_l2)

class top_mem_scoreboard extends uvm_component;

  uvm_analysis_imp_dtcm #(obi_item, top_mem_scoreboard) dtcm_export;
  uvm_analysis_imp_l2 #(axi_item, top_mem_scoreboard)   l2_export;

  top_env_cfg cfg;
  bit [7:0]   shadow[bit [31:0]];   // byte address -> value, the bytes known
  int unsigned dtcm_reads, dtcm_writes, l2_reads, l2_writes, bytes_checked;

  `uvm_component_utils(top_mem_scoreboard)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    dtcm_export = new("dtcm_export", this);
    l2_export   = new("l2_export", this);
  endfunction

  // Called by the test once the images are in the DUT.
  function void images_loaded();
    shadow.delete();
    add_image(cfg.dtcm);
    add_image(cfg.l2);
  endfunction

  function void add_image(top_image img);
    foreach (img.mem[i]) begin
      for (int b = 0; b < 4; b++) shadow[img.base + 4 * i + b] = img.mem[i][8 * b +: 8];
    end
  endfunction

  function void check_byte(string what, bit [31:0] a, bit [7:0] got);
    if (!shadow.exists(a)) return;
    bytes_checked++;
    if (got !== shadow[a]) begin
      `uvm_error("MEM_SCB", $sformatf("%s: byte 0x%08h read 0x%02h, expected 0x%02h", what, a, got,
                                      shadow[a]))
    end
  endfunction

  function void write_dtcm(obi_item t);
    bit [31:0] a = {t.addr[31:2], 2'b00};
    if (t.err) begin
      `uvm_error("MEM_SCB", $sformatf("D-TCM answered an error: %s", t.convert2string()))
      return;
    end
    for (int b = 0; b < 4; b++) begin
      if (!t.be[b]) continue;
      if (t.we) shadow[a + b] = t.wdata[8 * b +: 8];
      else      check_byte("D-TCM", a + b, t.rdata[8 * b +: 8]);
    end
    if (t.we) dtcm_writes++;
    else      dtcm_reads++;
  endfunction

  function void write_l2(axi_item t);
    if (t.error()) begin
      `uvm_error("MEM_SCB", $sformatf("L2 bank answered an error: %s", t.convert2string()))
      return;
    end
    foreach (t.data[i]) begin
      bit [31:0] ba   = t.beat_addr(i);
      bit [31:0] row  = {ba[31:4], 4'b0000};
      int unsigned lo = ba[3:0] & ~((1 << t.size) - 1);
      for (int j = 0; j < 16; j++) begin
        if (t.kind == AxiWrite) begin
          if (t.strb[i][j]) shadow[row + j] = t.data[i][8 * j +: 8];
        end else if (j >= lo && j < lo + (1 << t.size)) begin
          check_byte("L2", row + j, t.data[i][8 * j +: 8]);
        end
      end
    end
    if (t.kind == AxiWrite) l2_writes++;
    else                    l2_reads++;
  endfunction

  // The final contents, through the backdoor.
  function void check_phase(uvm_phase phase);
    int unsigned rows, words, mismatches = 0;
    if (cfg.gls) return;
    foreach (shadow[a]) begin
      bit [7:0] got;
      if (cfg.dtcm.contains(a)) begin
        got = cfg.bd_vif.dtcm_read((a - cfg.dtcm.base) / 4) >> (8 * a[1:0]);
      end else begin
        bit [31:0]  off = a - soc_pkg::L2_BASE;
        bit [127:0] row = cfg.bd_vif.l2_read(off / soc_pkg::L2_BANK_SIZE,
                                             (off % soc_pkg::L2_BANK_SIZE) / 16);
        got = row[8 * a[3:0] +: 8];
      end
      if (got !== shadow[a] && mismatches++ < 10) begin
        `uvm_error("MEM_SCB", $sformatf("final contents: byte 0x%08h is 0x%02h, expected 0x%02h",
                                        a, got, shadow[a]))
      end
    end
    if (mismatches > 10) begin
      `uvm_error("MEM_SCB", $sformatf("final contents: %0d bytes differ", mismatches))
    end
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("MEM_SCB", $sformatf({"D-TCM %0d reads, %0d writes; L2 %0d read bursts, %0d write ",
                                    "bursts; %0d bytes checked, %0d bytes known at the end"},
                                   dtcm_reads, dtcm_writes, l2_reads, l2_writes, bytes_checked,
                                   shadow.size()), UVM_LOW)
  endfunction

endclass
