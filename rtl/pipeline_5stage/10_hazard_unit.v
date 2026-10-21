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
    wire load_use_hazard = ex_mem_to_reg && (ex_rd_addr != 5'd0) &&
                          ((id_uses_rs1 && (ex_rd_addr == id_rs1_addr)) ||
                           (id_uses_rs2 && (ex_rd_addr == id_rs2_addr)));

    // Freeze PC and IF/ID on load-use hazard; inject bubble into ID/EX
    assign stall_pc      = load_use_hazard;
    assign stall_if_id   = load_use_hazard;
    // In rtl/pipeline_5stage/10_hazard_unit.v, UPDATE the flush assignments in Section 2:
    // Flush IF/ID on branch taken; flush ID/EX on load-use hazard or branch taken
    assign flush_if_id   = branch_taken;
    assign flush_id_ex   = load_use_hazard || branch_taken;
    assign flush_id_ex   = load_use_hazard;
    assign stall_ex_mem  = 1'b0;
    assign flush_ex_mem  = 1'b0;
    assign stall_mem_wb  = 1'b0;

endmodule