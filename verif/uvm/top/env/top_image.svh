// Contents of a memory of soc_top, as 32-bit words from its base: a program image of elf2hex.py
// (one word per line, word 0 at the base, comments after //), plus what the test adds. The test
// loads the DUT from it through the backdoor, and the scoreboards and the co-simulation start from
// the same words.
class top_image extends uvm_object;

  bit [31:0]   base;
  int unsigned words;          // size of the memory
  bit [31:0]   mem[int unsigned];

  `uvm_object_utils(top_image)

  function new(string name = "top_image");
    super.new(name);
  endfunction

  function void init(bit [31:0] base, int unsigned size_bytes);
    this.base  = base;
    this.words = size_bytes / 4;
    mem.delete();
  endfunction

  // Reads an elf2hex.py image; a missing file is an empty image (a program with no L2 data).
  // Returns the words read.
  function int unsigned load_hex(string path);
    int          fd = $fopen(path, "r");
    string       line;
    int unsigned i = 0;
    bit [31:0]   w;
    if (fd == 0) return 0;
    while (!$feof(fd)) begin
      if ($fgets(line, fd) == 0) break;
      if (line.len() < 8 || line.substr(0, 1) == "//") continue;
      if ($sscanf(line, "%h", w) != 1) continue;
      if (i >= words) begin
        `uvm_fatal("IMAGE", $sformatf("%s: more than the %0d words of the memory", path, words))
      end
      mem[i++] = w;
    end
    $fclose(fd);
    return i;
  endfunction

  function bit contains(bit [31:0] addr);
    return addr >= base && addr - base < 4 * words;
  endfunction

  function void write_word(bit [31:0] addr, bit [31:0] w);
    mem[(addr - base) / 4] = w;
  endfunction

  function bit [31:0] read_word(bit [31:0] addr);
    int unsigned i = (addr - base) / 4;
    return mem.exists(i) ? mem[i] : 32'h0;
  endfunction

  function void write_byte(bit [31:0] addr, bit [7:0] b);
    int unsigned i = (addr - base) / 4;
    bit [31:0]   w = mem.exists(i) ? mem[i] : 32'h0;
    w[8 * addr[1:0] +: 8] = b;
    mem[i] = w;
  endfunction

endclass
