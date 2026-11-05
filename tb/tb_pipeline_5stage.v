`timescale 1ns/1ps

// Self-checking, deterministic test for the complete five-stage CPU pipeline.
// No external hex file is needed. The instruction and data memories below use
// the same asynchronous-read, byte-strobe-write interface as memory.v.
module tb_pipeline_5stage;
  localparam [31:0] NOP = 32'h0000_0013;
  localparam integer WORDS = 256;

  reg clk, reset, stall;
  wire exception;
  wire [31:0] pc_out;
  wire [31:0] inst_mem_address;
  wire [31:0] inst_mem_read_data;
  wire [31:0] dmem_read_data_temp;
  wire dmem_read_ready, dmem_write_ready;
  wire [31:0] dmem_read_address, dmem_write_address, dmem_write_data;
  wire [3:0] dmem_write_byte;
  wire mul_start, mul_done;
  wire [2:0] mul_f3;
  wire [31:0] mul_a, mul_b, mul_result;
  wire div_start, div_busy, div_done;
  wire [2:0] div_f3;
  wire [31:0] div_a, div_b, div_result;

  reg [31:0] imem [0:WORDS-1];
  reg [31:0] dmem [0:WORDS-1];
  reg phase_done;
  reg [31:0] marker_expected;
  integer errors, checks, cycles;
  integer load_stalls, mem_forwards, wb_forwards, branch_flushes;
  integer mul_starts, div_starts, ex_stall_cycles, external_stall_cycles;
  integer i;

  always #5 clk = ~clk;

  assign inst_mem_read_data = (inst_mem_address[31:10] == 0) ?
                              imem[inst_mem_address[9:2]] : NOP;
  assign dmem_read_data_temp = (dmem_read_ready && dmem_read_address[31:10] == 0) ?
                               dmem[dmem_read_address[9:2]] : 32'd0;

  pipeline_5stage dut (
    .clk(clk), .reset(reset), .stall(stall), .exception(exception), .pc_out(pc_out),
    .inst_mem_is_valid(1'b1), .inst_mem_address(inst_mem_address),
    .inst_mem_read_data(inst_mem_read_data),
    .dmem_read_data_temp(dmem_read_data_temp), .dmem_write_valid(1'b1),
    .dmem_read_valid(1'b1), .dmem_read_ready(dmem_read_ready),
    .dmem_write_ready(dmem_write_ready), .dmem_read_address(dmem_read_address),
    .dmem_write_address(dmem_write_address), .dmem_write_data(dmem_write_data),
    .dmem_write_byte(dmem_write_byte),
    .mul_start(mul_start), .mul_f3(mul_f3), .mul_a(mul_a), .mul_b(mul_b),
    .mul_done(mul_done), .mul_result(mul_result),
    .div_start(div_start), .div_f3(div_f3), .div_a(div_a), .div_b(div_b),
    .div_busy(div_busy), .div_done(div_done), .div_result(div_result)
  );

  rv32m_mul mul_u (
    .clk(clk), .start(mul_start), .f3(mul_f3), .a(mul_a), .b(mul_b),
    .done(mul_done), .result(mul_result)
  );

  rv32m_div div_u (
    .clk(clk), .rst(!reset), .start(div_start), .f3(div_f3),
    .a(div_a), .b(div_b), .busy(div_busy), .done(div_done), .result(div_result)
  );

  // A store to byte address 240 is the end-of-program marker for each phase.
  always @(posedge clk) begin
    if (reset && dmem_write_ready && dmem_write_address[31:10] == 0) begin
      if (dmem_write_byte[0]) dmem[dmem_write_address[9:2]][7:0]   <= dmem_write_data[7:0];
      if (dmem_write_byte[1]) dmem[dmem_write_address[9:2]][15:8]  <= dmem_write_data[15:8];
      if (dmem_write_byte[2]) dmem[dmem_write_address[9:2]][23:16] <= dmem_write_data[23:16];
      if (dmem_write_byte[3]) dmem[dmem_write_address[9:2]][31:24] <= dmem_write_data[31:24];
      if (dmem_write_address == 32'd240) begin
        if (dmem_write_data !== marker_expected || dmem_write_byte !== 4'b1111) begin
          $display("[FAIL] Wrong end marker: data=%h strobes=%b expected=%h",
                   dmem_write_data, dmem_write_byte, marker_expected);
          errors = errors + 1;
        end
        phase_done <= 1'b1;
      end
    end
  end

  // Coverage counters make it clear that the hazard paths really occurred.
  always @(posedge clk) begin
    if (reset) begin
      cycles = cycles + 1;
      if (exception === 1'b1) begin
        $display("[FAIL] Illegal instruction at ID PC=%h instruction=%h", dut.id_pc, dut.id_instr);
        errors = errors + 1;
      end
      if (dut.u_hazard.load_use_hazard && !dut.u_hazard.total_stall)
        load_stalls = load_stalls + 1;
      if (dut.fwd_sel_a == 2'b10 || dut.fwd_sel_b == 2'b10)
        mem_forwards = mem_forwards + 1;
      if (dut.fwd_sel_a == 2'b01 || dut.fwd_sel_b == 2'b01)
        wb_forwards = wb_forwards + 1;
      if (dut.flush_if_id) branch_flushes = branch_flushes + 1;
      if (mul_start) mul_starts = mul_starts + 1;
      if (div_start) div_starts = div_starts + 1;
      if (dut.ex_stall) ex_stall_cycles = ex_stall_cycles + 1;
      if (stall) external_stall_cycles = external_stall_cycles + 1;
    end
  end

  // RV32I/RV32M encoders keep the program readable and avoid hex files.
  function [31:0] ri;
    input [6:0] f7;
    input [4:0] rs2, rs1;
    input [2:0] f3;
    input [4:0] rd;
    begin ri = {f7, rs2, rs1, f3, rd, 7'h33}; end
  endfunction

  function [31:0] ii;
    input integer imm;
    input [4:0] rs1;
    input [2:0] f3;
    input [4:0] rd;
    input [6:0] opcode;
    reg [11:0] v;
    begin v = imm[11:0]; ii = {v, rs1, f3, rd, opcode}; end
  endfunction

  function [31:0] si;
    input integer imm;
    input [4:0] rs2, rs1;
    input [2:0] f3;
    reg [11:0] v;
    begin v = imm[11:0]; si = {v[11:5], rs2, rs1, f3, v[4:0], 7'h23}; end
  endfunction

  function [31:0] bi;
    input integer offset;
    input [4:0] rs2, rs1;
    input [2:0] f3;
    reg [12:0] v;
    begin v = offset[12:0]; bi = {v[12], v[10:5], rs2, rs1, f3,
                                  v[4:1], v[11], 7'h63}; end
  endfunction

  function [31:0] ui;
    input [19:0] upper;
    input [4:0] rd;
    input [6:0] opcode;
    begin ui = {upper, rd, opcode}; end
  endfunction

  function [31:0] ji;
    input integer offset;
    input [4:0] rd;
    reg [20:0] v;
    begin v = offset[20:0]; ji = {v[20], v[10:1], v[11], v[19:12], rd, 7'h6f}; end
  endfunction

  task clear_program;
    integer k;
    begin
      for (k = 0; k < WORDS; k = k + 1) begin
        imem[k] = NOP;
        dmem[k] = 32'd0;
      end
    end
  endtask

  task reset_counters;
    begin
      cycles = 0; load_stalls = 0; mem_forwards = 0; wb_forwards = 0;
      branch_flushes = 0; mul_starts = 0; div_starts = 0;
      ex_stall_cycles = 0; external_stall_cycles = 0;
    end
  endtask

  task start_program;
    input [31:0] marker;
    begin
      marker_expected = marker;
      phase_done = 1'b0;
      reset_counters;
      repeat (5) @(negedge clk); // also drains the multiplier, which has no reset
      reset = 1'b1;
    end
  endtask

  task wait_marker;
    input integer max_cycles;
    integer k;
    reg found;
    begin
      found = 1'b0;
      for (k = 0; k < max_cycles && !found; k = k + 1) begin
        @(posedge clk);
        #1;
        if (phase_done) found = 1'b1;
      end
      if (!found) begin
        $display("[FAIL] End marker timeout after %0d clocks; PC=%h EX=%h",
                 max_cycles, pc_out, dut.ex_pc);
        errors = errors + 1;
      end
    end
  endtask

  task check_reg;
    input [4:0] number;
    input [31:0] expected;
    input [255:0] label;
    begin
      checks = checks + 1;
      if (dut.u_decode.regs[number] !== expected) begin
        $display("[FAIL] %0s x%0d got=%h expected=%h", label, number,
                 dut.u_decode.regs[number], expected);
        errors = errors + 1;
      end else $display("[PASS] %0s x%0d=%h", label, number, expected);
    end
  endtask

  task check_mem;
    input integer word_index;
    input [31:0] expected;
    input [255:0] label;
    begin
      checks = checks + 1;
      if (dmem[word_index] !== expected) begin
        $display("[FAIL] %0s MEM[%0d] got=%h expected=%h", label, word_index,
                 dmem[word_index], expected);
        errors = errors + 1;
      end else $display("[PASS] %0s MEM[%0d]=%h", label, word_index, expected);
    end
  endtask

  task check_minimum;
    input integer observed, minimum;
    input [255:0] label;
    begin
      checks = checks + 1;
      if (observed < minimum) begin
        $display("[FAIL] %0s occurred %0d times, expected at least %0d",
                 label, observed, minimum);
        errors = errors + 1;
      end else $display("[PASS] %0s occurred %0d times", label, observed);
    end
  endtask

  initial begin
    clk = 1'b0; reset = 1'b0; stall = 1'b0;
    errors = 0; checks = 0; phase_done = 1'b0; marker_expected = 0;
    reset_counters;
    clear_program;

    // -----------------------------------------------------------------------
    // Phase 1: RV32I ALU, MEM/WB forwarding, load-use bubbles, byte/halfword
    // accesses, all six conditional branches, JAL/JALR, and x0 suppression.
    // -----------------------------------------------------------------------
    $display("\n=== Phase 1: RV32I and hazards ===");
    imem[ 0] = ii(10, 0, 3'b000, 1, 7'h13);             // addi x1,x0,10
    imem[ 1] = ii(20, 0, 3'b000, 2, 7'h13);             // addi x2,x0,20
    imem[ 2] = ri(7'h00, 2, 1, 3'b000, 3);             // add  x3,x1,x2 = 30
    imem[ 3] = ri(7'h20, 1, 3, 3'b000, 4);             // sub  x4,x3,x1 = 20
    imem[ 4] = ri(7'h00, 2, 3, 3'b111, 5);             // and  x5,x3,x2 = 20
    imem[ 5] = ri(7'h00, 1, 4, 3'b110, 6);             // or   x6,x4,x1 = 30
    imem[ 6] = ri(7'h00, 2, 3, 3'b100, 7);             // xor  x7,x3,x2 = 10
    imem[ 7] = ii(2, 1, 3'b001, 8, 7'h13);              // slli x8,x1,2 = 40
    imem[ 8] = ii(1, 8, 3'b101, 9, 7'h13);              // srli x9,x8,1 = 20
    imem[ 9] = ii(-8, 0, 3'b000, 10, 7'h13);            // addi x10,x0,-8
    imem[10] = ii(12'h402, 10, 3'b101, 11, 7'h13);     // srai x11,x10,2 = -2
    imem[11] = ri(7'h00, 1, 10, 3'b010, 12);          // slt  x12,x10,x1 = 1
    imem[12] = ri(7'h00, 1, 10, 3'b011, 13);          // sltu x13,x10,x1 = 0
    imem[13] = si(0, 3, 0, 3'b010);                     // sw x3,0(x0)
    imem[14] = ii(127, 0, 3'b000, 14, 7'h13);          // addi x14,x0,127
    imem[15] = si(4, 14, 0, 3'b010);                    // sw x14,4(x0)
    imem[16] = ii(4, 0, 3'b000, 15, 7'h03);            // lb x15,4(x0)
    imem[17] = ii(1, 15, 3'b000, 16, 7'h13);           // addi x16,x15,1
    imem[18] = si(8, 16, 0, 3'b010);                   // sw x16,8(x0)
    imem[19] = ii(-1, 0, 3'b000, 17, 7'h13);           // addi x17,x0,-1
    imem[20] = si(11, 17, 0, 3'b000);                  // sb x17,11(x0)
    imem[21] = ii(11, 0, 3'b100, 18, 7'h03);          // lbu x18,11(x0)
    imem[22] = ii(11, 0, 3'b000, 19, 7'h03);          // lb x19,11(x0)
    imem[23] = si(12, 17, 0, 3'b001);                  // sh x17,12(x0)
    imem[24] = ii(12, 0, 3'b101, 20, 7'h03);          // lhu x20,12(x0)
    imem[25] = ii(12, 0, 3'b001, 21, 7'h03);          // lh x21,12(x0)
    imem[26] = ii(8, 0, 3'b010, 22, 7'h03);           // lw x22,8(x0)
    imem[27] = ri(7'h00, 1, 22, 3'b000, 23);          // add x23,x22,x1
    imem[28] = bi(8, 1, 1, 3'b000);                    // beq taken
    imem[29] = ii(111, 0, 3'b000, 24, 7'h13);         // must be flushed
    imem[30] = bi(8, 2, 1, 3'b001);                    // bne taken
    imem[31] = ii(112, 0, 3'b000, 24, 7'h13);
    imem[32] = bi(8, 1, 10, 3'b100);                   // blt signed taken
    imem[33] = ii(113, 0, 3'b000, 24, 7'h13);
    imem[34] = bi(8, 1, 2, 3'b101);                    // bge signed taken
    imem[35] = ii(114, 0, 3'b000, 24, 7'h13);
    imem[36] = bi(8, 10, 1, 3'b110);                   // bltu taken
    imem[37] = ii(115, 0, 3'b000, 24, 7'h13);
    imem[38] = bi(8, 1, 10, 3'b111);                   // bgeu taken
    imem[39] = ii(116, 0, 3'b000, 24, 7'h13);
    imem[40] = ji(8, 25);                              // jal x25,+8
    imem[41] = ii(117, 0, 3'b000, 24, 7'h13);
    imem[42] = ui(20'h00000, 26, 7'h17);              // auipc x26,0 = 168
    imem[43] = ui(20'h12345, 27, 7'h37);              // lui x27,0x12345
    imem[44] = ui(20'h00000, 28, 7'h17);              // auipc x28,0 = 176
    imem[45] = ii(16, 28, 3'b000, 28, 7'h13);         // x28 = 192
    imem[46] = ii(0, 28, 3'b000, 29, 7'h67);          // jalr x29,x28,0
    imem[47] = ii(118, 0, 3'b000, 24, 7'h13);
    imem[48] = ii(1, 0, 3'b000, 30, 7'h13);           // x30 = 1
    imem[49] = bi(8, 2, 1, 3'b000);                    // beq not taken
    imem[50] = ii(1, 30, 3'b000, 30, 7'h13);          // x30 = 2
    imem[51] = bi(8, 1, 1, 3'b001);                    // bne not taken
    imem[52] = ii(1, 30, 3'b000, 30, 7'h13);          // x30 = 3
    imem[53] = ii(99, 0, 3'b000, 0, 7'h13);           // x0 write ignored
    imem[54] = ri(7'h00, 30, 0, 3'b000, 30);          // x0 must read as 0
    imem[55] = ii(8'h51, 0, 3'b000, 31, 7'h13);
    imem[56] = si(240, 31, 0, 3'b010);                // end marker

    start_program(32'h51);
    wait_marker(170);
    check_reg(1, 10, "ADDI");
    check_reg(2, 20, "ADDI");
    check_reg(3, 30, "ADD and forwarding");
    check_reg(4, 20, "SUB");
    check_reg(5, 20, "AND");
    check_reg(6, 30, "OR");
    check_reg(7, 10, "XOR");
    check_reg(8, 40, "SLLI");
    check_reg(9, 20, "SRLI");
    check_reg(10, 32'hffff_fff8, "negative ADDI");
    check_reg(11, 32'hffff_fffe, "SRAI");
    check_reg(12, 1, "SLT");
    check_reg(13, 0, "SLTU");
    check_reg(15, 127, "LB");
    check_reg(16, 128, "load-use bubble");
    check_reg(18, 255, "LBU");
    check_reg(19, 32'hffff_ffff, "signed LB");
    check_reg(20, 65535, "LHU");
    check_reg(21, 32'hffff_ffff, "signed LH");
    check_reg(22, 32'hff00_0080, "LW");
    check_reg(23, 32'hff00_008a, "LW-use forwarding");
    check_reg(24, 0, "wrong-path instructions flushed");
    check_reg(25, 164, "JAL link");
    check_reg(26, 168, "AUIPC");
    check_reg(27, 32'h1234_5000, "LUI");
    check_reg(28, 192, "AUIPC-to-JALR target");
    check_reg(29, 188, "JALR link");
    check_reg(30, 3, "not-taken branches and x0");
    check_mem(0, 30, "SW");
    check_mem(1, 127, "forwarded SW data");
    check_mem(2, 32'hff00_0080, "SB strobe");
    check_mem(3, 32'h0000_ffff, "SH strobe");
    check_minimum(load_stalls, 2, "load-use stalls");
    check_minimum(mem_forwards, 1, "MEM forwarding");
    check_minimum(wb_forwards, 1, "WB forwarding");
    check_minimum(branch_flushes, 8, "taken-branch/jump flushes");
    $display("Phase 1 completed in %0d cycles", cycles);

    // -----------------------------------------------------------------------
    // Phase 2: actual RV32M multiplier/divider units, dependencies, signed
    // high products, unsigned operands, divide-by-zero and overflow cases.
    // -----------------------------------------------------------------------
    @(negedge clk); reset = 1'b0; stall = 1'b0;
    clear_program;
    $display("\n=== Phase 2: RV32M and accelerator stalls ===");
    imem[ 0] = ii(7, 0, 3'b000, 1, 7'h13);
    imem[ 1] = ii(3, 0, 3'b000, 2, 7'h13);
    imem[ 2] = ri(7'h01, 2, 1, 3'b000, 3);            // mul 7*3 = 21
    imem[ 3] = ri(7'h00, 1, 3, 3'b000, 4);            // dependent add = 28
    imem[ 4] = si(32, 4, 0, 3'b010);                  // store result
    imem[ 5] = ri(7'h01, 2, 4, 3'b100, 5);            // div 28/3 = 9
    imem[ 6] = ii(1, 5, 3'b000, 6, 7'h13);           // dependent addi = 10
    imem[ 7] = ri(7'h01, 2, 4, 3'b110, 7);            // rem 28%3 = 1
    imem[ 8] = ii(-1, 0, 3'b000, 8, 7'h13);
    imem[ 9] = ui(20'h80000, 9, 7'h37);              // 0x80000000
    imem[10] = ri(7'h01, 2, 9, 3'b001, 10);          // mulh: -2
    imem[11] = ri(7'h01, 9, 8, 3'b010, 11);          // mulhsu: -1
    imem[12] = ri(7'h01, 9, 9, 3'b011, 12);          // mulhu: 0x40000000
    imem[13] = ri(7'h01, 2, 9, 3'b101, 13);          // divu: 0x2aaaaaaa
    imem[14] = ri(7'h01, 2, 9, 3'b111, 14);          // remu: 2
    imem[15] = ri(7'h01, 0, 8, 3'b100, 15);          // div by zero: -1
    imem[16] = ri(7'h01, 0, 8, 3'b110, 16);          // rem by zero: -1
    imem[17] = ri(7'h01, 8, 9, 3'b100, 17);          // overflow: 0x80000000
    imem[18] = ri(7'h01, 8, 9, 3'b110, 18);          // remainder: 0
    imem[19] = si(36, 18, 0, 3'b010);
    imem[20] = ii(8'h52, 0, 3'b000, 31, 7'h13);
    imem[21] = si(240, 31, 0, 3'b010);

    start_program(32'h52);
    wait_marker(500);
    check_reg(3, 21, "MUL");
    check_reg(4, 28, "MUL-dependent ADD");
    check_reg(5, 9, "DIV");
    check_reg(6, 10, "DIV-dependent ADDI");
    check_reg(7, 1, "REM");
    check_reg(10, 32'hffff_fffe, "MULH");
    check_reg(11, 32'hffff_ffff, "MULHSU");
    check_reg(12, 32'h4000_0000, "MULHU");
    check_reg(13, 32'h2aaa_aaaa, "DIVU");
    check_reg(14, 2, "REMU");
    check_reg(15, 32'hffff_ffff, "DIV by zero");
    check_reg(16, 32'hffff_ffff, "REM by zero");
    check_reg(17, 32'h8000_0000, "signed DIV overflow");
    check_reg(18, 0, "signed REM overflow");
    check_mem(8, 28, "MUL result store");
    check_mem(9, 0, "REM result store");
    checks = checks + 1;
    if (mul_starts != 4 || div_starts != 8) begin
      $display("[FAIL] accelerator requests: MUL=%0d (expected 4), DIV=%0d (expected 8)",
               mul_starts, div_starts);
      errors = errors + 1;
    end else $display("[PASS] accelerator requests: MUL=4 DIV=8");
    check_minimum(ex_stall_cycles, 100, "multi-cycle EX stalls");
    $display("Phase 2 completed in %0d cycles", cycles);

    // -----------------------------------------------------------------------
    // Phase 3: externally requested four-cycle hold of the entire pipeline.
    // -----------------------------------------------------------------------
    @(negedge clk); reset = 1'b0; stall = 1'b0;
    clear_program;
    $display("\n=== Phase 3: external stall ===");
    imem[0] = ii(5, 0, 3'b000, 1, 7'h13);
    imem[1] = ii(1, 1, 3'b000, 2, 7'h13);
    imem[2] = ri(7'h00, 1, 2, 3'b000, 3);             // 6 + 5 = 11
    imem[3] = si(40, 3, 0, 3'b010);
    imem[4] = ii(8'h53, 0, 3'b000, 31, 7'h13);
    imem[5] = si(240, 31, 0, 3'b010);

    start_program(32'h53);
    while (pc_out !== 32'd12) @(negedge clk);
    stall = 1'b1;
    repeat (4) begin
      @(posedge clk); #1;
      checks = checks + 1;
      if (pc_out !== 32'd12) begin
        $display("[FAIL] PC moved during external stall: %h", pc_out);
        errors = errors + 1;
      end
    end
    @(negedge clk); stall = 1'b0;
    wait_marker(60);
    check_reg(1, 5, "post-stall x1");
    check_reg(2, 6, "post-stall x2");
    check_reg(3, 11, "post-stall x3");
    check_mem(10, 11, "post-stall store");
    check_minimum(external_stall_cycles, 4, "external stall cycles");
    $display("Phase 3 completed in %0d cycles", cycles);

    $display("\n=== PIPELINE TEST SUMMARY: %0d checks, %0d errors ===", checks, errors);
    if (errors == 0) $display(">>> ALL PIPELINE CHECKS PASSED <<<");
    else             $display(">>> PIPELINE TEST FAILED <<<");
    $finish;
  end
endmodule
