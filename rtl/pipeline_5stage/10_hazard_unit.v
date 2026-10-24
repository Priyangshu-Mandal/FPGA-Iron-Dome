`timescale 1ns/1ps

// =============================================================================
// Hazard Detection & Forwarding Unit
// =============================================================================
module hazard_unit (
    // Instruction Decode stage register indices and usage
    input  wire [4:0]  id_rs1_addr,
    input  wire [4:0]  id_rs2_addr,
    input  wire        id_uses_rs1,
    input  wire        id_uses_rs2,

    // Execute stage register indices and load flag
    input  wire [4:0]  ex_rs1_addr,
    input  wire [4:0]  ex_rs2_addr,
    input  wire [4:0]  ex_rd_addr,
    input  wire        ex_mem_to_reg,   // 1 if instruction in EX is a LOAD
    input  wire        ex_stall,        // Multi-cycle multiplier/divider stall

    // Memory stage destination register and write enable
    input  wire [4:0]  mem_rd_addr,
    input  wire        mem_reg_write,

    // Writeback stage destination register and write enable
    input  wire [4:0]  wb_rd_addr,
    input  wire        wb_reg_write,

    // Branch condition from EX stage
    input  wire        branch_taken,

    // External pipeline stall
    input  wire        ext_stall,

    // Forwarding controls to EX stage (00: No Fwd, 10: MEM Fwd, 01: WB Fwd)
    output reg  [1:0]  fwd_sel_a,
    output reg  [1:0]  fwd_sel_b,

    // Pipeline control strobes
    output wire        stall_pc,
    output wire        stall_if_id,
    output wire        flush_if_id,
    output wire        stall_id_ex,
    output wire        flush_id_ex,
    output wire        stall_ex_mem,
    output wire        flush_ex_mem,
    output wire        stall_mem_wb
);

    // =========================================================================
    // 1. Data Forwarding Logic (EX Stage Operand A and B)
    // Priority: EX/MEM stage (2'b10) > MEM/WB stage (2'b01) > RegFile (2'b00)
    // =========================================================================
    // Forwarding to Operand A (rs1)
    always @(*) begin
        if (mem_reg_write && (mem_rd_addr != 5'd0) && (mem_rd_addr == ex_rs1_addr))
            fwd_sel_a = 2'b10; // Forward from MEM stage (EX/MEM register)
        else if (wb_reg_write && (wb_rd_addr != 5'd0) && (wb_rd_addr == ex_rs1_addr))
            fwd_sel_a = 2'b01; // Forward from WB stage (MEM/WB register)
        else
            fwd_sel_a = 2'b00; // Use register file value
    end

    // Forwarding to Operand B (rs2)
    always @(*) begin
        if (mem_reg_write && (mem_rd_addr != 5'd0) && (mem_rd_addr == ex_rs2_addr))
            fwd_sel_b = 2'b10; // Forward from MEM stage (EX/MEM register)
        else if (wb_reg_write && (wb_rd_addr != 5'd0) && (wb_rd_addr == ex_rs2_addr))
            fwd_sel_b = 2'b01; // Forward from WB stage (MEM/WB register)
        else
            fwd_sel_b = 2'b00; // Use register file value
    end

    // =========================================================================
    // 1b. Store Data Forwarding Verification
    // Store instructions (SW/SH/SB) use op_b_fwd in execute stage for store_data.
    // Confirm WB-to-EX forwarding is active for rs2 during stores:
    // =========================================================================
    wire store_data_fwd_wb = wb_reg_write && (wb_rd_addr != 5'd0) && (wb_rd_addr == ex_rs2_addr);

    // In rtl/pipeline_5stage/10_hazard_unit.v, REPLACE the initial default control signals at the bottom with:
    // =========================================================================
    // 2. Load-Use Data Hazard Detection
    // =========================================================================
    // If instruction in EX is a LOAD and either source register of instruction
    // currently in ID matches destination rd, insert a 1-cycle stall bubble.
    // In rtl/pipeline_5stage/10_hazard_unit.v, add timing comments in Section 2:
    // Load-to-store forward bypass timing note:
    // Store instructions (SW/SH/SB) resolve store data via op_b_fwd in EX.
    // If a preceding LOAD is in MEM, forwarding supplies the formatted load data
    // directly from MEM stage without requiring an extra stall cycle.

    wire load_use_hazard = ex_mem_to_reg && (ex_rd_addr != 5'd0) &&
                          ((id_uses_rs1 && (ex_rd_addr == id_rs1_addr)) ||
                           (id_uses_rs2 && (ex_rd_addr == id_rs2_addr)));
    
    // =========================================================================
    // 3. Pipeline Stall and Flush Coordination
    // =========================================================================
    wire total_stall = ext_stall || ex_stall;

    // In rtl/pipeline_5stage/10_hazard_unit.v (Section 3: Pipeline Stall and Flush Coordination):
    // Update stall_pc and stall_if_id so branch_taken overrides load_use_hazard:
    // Freeze PC when load-use hazard or multi-cycle accelerator is busy.
    // Branch taken overrides load-use hazard to allow immediate PC redirection:
    assign stall_pc      = (load_use_hazard && !branch_taken) || total_stall;

    // Freeze IF/ID latch when load-use hazard or multi-cycle accelerator is busy.
    // Branch flush overrides load-use stall to immediately purge speculative instructions:
    assign stall_if_id   = (load_use_hazard && !branch_taken) || total_stall;


    // Flush IF/ID on branch/jump taken (unless currently frozen by multi-cycle stall)
    assign flush_if_id   = branch_taken && !total_stall;

    // Freeze ID/EX during multi-cycle accelerator execution
    assign stall_id_ex   = total_stall;

    // Flush ID/EX when inserting bubble for load-use hazard or branch misprediction
    assign flush_id_ex   = (load_use_hazard || branch_taken) && !total_stall;

    // Multi-cycle stall injects NOP bubble into EX/MEM to drain MEM/WB cleanly.
    // External bus stall holds later stages.
    assign stall_ex_mem  = ext_stall;
    assign flush_ex_mem  = ex_stall && !ext_stall;

    assign stall_mem_wb  = ext_stall;

endmodule