`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_hazard_unit
// Target   : Unit verification of pipeline hazard resolution & data forwarding
// =============================================================================
module tb_hazard_unit;

  reg  [4:0] id_rs1_addr, id_rs2_addr;
  reg        id_uses_rs1, id_uses_rs2;
  reg  [4:0] ex_rs1_addr, ex_rs2_addr, ex_rd_addr;
  reg        ex_mem_to_reg, ex_stall;
  reg  [4:0] mem_rd_addr;
  reg        mem_reg_write;
  reg  [4:0] wb_rd_addr;
  reg        wb_reg_write;
  reg        branch_taken, ext_stall;

  wire [1:0] fwd_sel_a, fwd_sel_b;
  wire       stall_pc, stall_if_id, flush_if_id;
  wire       stall_id_ex, flush_id_ex;
  wire       stall_ex_mem, flush_ex_mem, stall_mem_wb;

  hazard_unit uut (
    .id_rs1_addr(id_rs1_addr), .id_rs2_addr(id_rs2_addr),
    .id_uses_rs1(id_uses_rs1), .id_uses_rs2(id_uses_rs2),
    .ex_rs1_addr(ex_rs1_addr), .ex_rs2_addr(ex_rs2_addr), .ex_rd_addr(ex_rd_addr),
    .ex_mem_to_reg(ex_mem_to_reg), .ex_stall(ex_stall),
    .mem_rd_addr(mem_rd_addr), .mem_reg_write(mem_reg_write),
    .wb_rd_addr(wb_rd_addr), .wb_reg_write(wb_reg_write),
    .branch_taken(branch_taken), .ext_stall(ext_stall),
    .fwd_sel_a(fwd_sel_a), .fwd_sel_b(fwd_sel_b),
    .stall_pc(stall_pc), .stall_if_id(stall_if_id), .flush_if_id(flush_if_id),
    .stall_id_ex(stall_id_ex), .flush_id_ex(flush_id_ex),
    .stall_ex_mem(stall_ex_mem), .flush_ex_mem(flush_ex_mem), .stall_mem_wb(stall_mem_wb)
  );

  integer err_count = 0;

  initial begin
    $display("=== STARTING tb_hazard_unit UNIT VERIFICATION ===");

    // Initialize all signals to idle
    id_rs1_addr = 5'd0; id_rs2_addr = 5'd0;
    id_uses_rs1 = 1'b0; id_uses_rs2 = 1'b0;
    ex_rs1_addr = 5'd0; ex_rs2_addr = 5'd0; ex_rd_addr = 5'd0;
    ex_mem_to_reg = 1'b0; ex_stall = 1'b0;
    mem_rd_addr = 5'd0; mem_reg_write = 1'b0;
    wb_rd_addr = 5'd0; wb_reg_write = 1'b0;
    branch_taken = 1'b0; ext_stall = 1'b0;
    #10;

    // Test 1: EX-to-EX Data Forwarding on Operand A (mem_rd matches ex_rs1)
    ex_rs1_addr = 5'd3;
    mem_rd_addr = 5'd3;
    mem_reg_write = 1'b1;
    #10;
    if (fwd_sel_a != 2'b10) begin
      $display("[FAIL] EX-to-EX forward A failed: exp=2'b10, got=%0b", fwd_sel_a);
      err_count = err_count + 1;
    end else begin
      $display("[PASS] EX-to-EX data forwarding (fwd_sel_a=2'b10) verified.");
    end

    // Test 2: MEM-to-EX Data Forwarding on Operand B (wb_rd matches ex_rs2)
    ex_rs2_addr = 5'd5;
    wb_rd_addr = 5'd5;
    wb_reg_write = 1'b1;
    #10;
    if (fwd_sel_b != 2'b01) begin
      $display("[FAIL] MEM-to-EX forward B failed: exp=2'b01, got=%0b", fwd_sel_b);
      err_count = err_count + 1;
    end else begin
      $display("[PASS] MEM-to-EX data forwarding (fwd_sel_b=2'b01) verified.");
    end

    // Test 3: x0 zero-register bypass protection (x0 must NEVER trigger forwarding)
    ex_rs1_addr = 5'd0;
    mem_rd_addr = 5'd0;
    mem_reg_write = 1'b1;
    #10;
    if (fwd_sel_a != 2'b00) begin
      $display("[FAIL] Spurious forwarding on x0: got=%0b", fwd_sel_a);
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Hardwired x0 hazard suppression verified.");
    end

    // Test 4: Load-Use Hazard Interlock
    id_rs1_addr = 5'd8;
    id_uses_rs1 = 1'b1;
    ex_rd_addr = 5'd8;
    ex_mem_to_reg = 1'b1; // Load instruction in EX
    #10;
    if (!(stall_pc && stall_if_id && flush_id_ex)) begin
      $display("[FAIL] Load-use stall not asserted! stall_pc=%0b, flush_id_ex=%0b", stall_pc, flush_id_ex);
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Load-use interlock bubble correctly injected into ID/EX.");
    end

    // Test 5: Branch Misprediction Flush
    id_uses_rs1 = 1'b0;
    ex_mem_to_reg = 1'b0;
    branch_taken = 1'b1;
    #10;
    if (!(flush_if_id && flush_id_ex)) begin
      $display("[FAIL] Branch flush not asserted! flush_if_id=%0b, flush_id_ex=%0b", flush_if_id, flush_id_ex);
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Branch redirect synchronously flushes IF/ID and ID/EX.");
    end

    // Final Summary
    $display("================================================================================");
    if (err_count == 0) begin
      $display(">>> ALL HAZARD DETECTION & FORWARDING UNIT TESTS PASSED <<<");
    end else begin
      $display(">>> HAZARD UNIT VERIFICATION FAILED WITH %0d ERRORS <<<", err_count);
    end
    $display("================================================================================");
    $finish;
  end

endmodule

