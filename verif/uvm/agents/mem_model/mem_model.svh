// Sparse 32-bit word memory at [base, base + size): what the core sees on both of its ports. The
// instruction agent reads it, the data agent reads and writes it, and the scoreboard copies it into
// Spike before the run, so both sides start from the same image.
//
// Words never written read as zero, like the RAM of tb_rv32_core_cosim: past the program, a fetch
// is an illegal instruction rather than X.

class mem_model extends uvm_object;

  bit [31:0]       base = 32'h8000_0000;
  longint unsigned size = 64'h40_0000;

  // Written words, by word index from base. Public so the scoreboard can walk it.
  bit [31:0]       words[int unsigned];

  `uvm_object_utils(mem_model)

  function new(string name = "mem_model");
    super.new(name);
  endfunction

  function bit in_range(bit [31:0] addr);
    return (addr >= base) && (longint'(addr) < longint'(base) + size);
  endfunction

  function bit [31:0] read_word(bit [31:0] addr);
    int unsigned idx = (addr - base) >> 2;
    return words.exists(idx) ? words[idx] : 32'h0;
  endfunction

  function void write_word(bit [31:0] addr, bit [31:0] data, bit [3:0] be = 4'b1111);
    int unsigned idx  = (addr - base) >> 2;
    bit [31:0]   word = read_word(addr);
    for (int b = 0; b < 4; b++) begin
      if (be[b]) word[8*b +: 8] = data[8*b +: 8];
    end
    words[idx] = word;
  endfunction

  // $readmemh image of scripts/utils/elf2hex.py: one word per line, word 0 at base, `//` comments,
  // optionally @<word address> lines. Returns the number of words read.
  function int unsigned load_hex(string path);
    int          fd, n = 0;
    int unsigned idx = 0;
    bit [31:0]   word;
    string       line;
    fd = $fopen(path, "r");
    if (fd == 0) `uvm_fatal("MEM", $sformatf("cannot read %s", path))
    words.delete();
    while ($fgets(line, fd)) begin
      for (int c = 0; c + 1 < line.len(); c++) begin
        if (line.substr(c, c + 1) == "//") begin
          line = line.substr(0, c - 1);
          break;
        end
      end
      if (line.len() > 0 && line[0] == "@") begin
        if ($sscanf(line.substr(1, line.len() - 1), "%h", idx) != 1) begin
          `uvm_fatal("MEM", $sformatf("%s: bad address line '%s'", path, line))
        end
        continue;
      end
      if ($sscanf(line, "%h", word) != 1) continue;   // blank or comment line
      if (longint'(idx) * 4 >= size) begin
        `uvm_fatal("MEM", $sformatf("%s does not fit in the %0d bytes of the memory", path, size))
      end
      if (word != 0) words[idx] = word;
      idx++;
      n++;
    end
    $fclose(fd);
    return n;
  endfunction

endclass
