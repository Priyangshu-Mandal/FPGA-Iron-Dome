`timescale 1ns/1ps

// =============================================================================
// Top-Level 5-Stage Pipelined RV32IM Processor Core
// =============================================================================
module pipeline_5stage #(
    parameter [31:0] RESET_ADDR = 32'h0000_0000
)(
    input  wire        clk,
    input  wire        reset,          // Active-low CPU reset
    input  wire        stall,          // External stall input
    output wire        exception,
    output wire [31:0] pc_out,

    // Instruction Memory Bus
    input  wire        inst_mem_is_valid,
    output wire [31:0] inst_mem_address,
    input  wire [31:0] inst_mem_read_data,

    // Data Memory / MMIO Bus
    input  wire [31:0] dmem_read_data_temp,
    input  wire        dmem_write_valid,
    input  wire        dmem_read_valid,
    output wire        dmem_read_ready,
    output wire        dmem_write_ready,
    output wire [31:0] dmem_read_address,
    output wire [31:0] dmem_write_address,
    output wire [31:0] dmem_write_data,
    output wire [3:0]  dmem_write_byte,

    // Hardware Multiplier Interface
    output wire        mul_start,
    output wire [2:0]  mul_f3,
    output wire [31:0] mul_a,
    output wire [31:0] mul_b,
    input  wire        mul_done,
    input  wire [31:0] mul_result,

    // Hardware Divider Interface
    output wire        div_start,
    output wire [2:0]  div_f3,
    output wire [31:0] div_a,
    output wire [31:0] div_b,
    input  wire        div_busy,
    input  wire        div_done,
    input  wire [31:0] div_result
);

    // =========================================================================
    // Internal Wires between Pipeline Stages
    // =========================================================================
    // Hazard Controls
    wire [1:0] fwd_sel_a, fwd_sel_b;
    wire       stall_pc, stall_if_id, flush_if_id;
    wire       stall_id_ex, flush_id_ex;
    wire       stall_ex_mem, flush_ex_mem;
    wire       stall_mem_wb;

    // Stage 1 (IF) Outputs
    wire [31:0] if_pc_current;
    wire [31:0] if_pc_plus4;

    // Stage 1 -> 2 Register (IF/ID) Outputs
    wire [31:0] id_pc;
    wire [31:0] id_pc_plus4;
    wire [31:0] id_instr;

    // Stage 2 (ID) Outputs
    wire [4:0]  id_rs1_addr, id_rs2_addr, id_rd_addr;
    wire [31:0] id_rdata1, id_rdata2, id_imm;
    wire [2:0]  id_alu_op;
    wire        id_arithsubtype, id_immediate_sel;
    wire        id_alu, id_lui, id_auipc, id_jal, id_jalr, id_branch;
    wire        id_mem_write, id_mem_to_reg, id_reg_write, id_is_m_ext;
    wire        id_uses_rs1, id_uses_rs2;
    wire        id_illegal_inst;

    // Stage 2 -> 3 Register (ID/EX) Outputs
    wire [31:0] ex_pc, ex_pc_plus4;
    wire [31:0] ex_rdata1, ex_rdata2, ex_imm;
    wire [4:0]  ex_rs1_addr, ex_rs2_addr, ex_rd_addr;
    wire [2:0]  ex_alu_op, ex_funct3;
    wire        ex_arithsubtype, ex_immediate_sel;
    wire        ex_alu, ex_lui, ex_auipc, ex_jal, ex_jalr, ex_branch;
    wire        ex_mem_write, ex_mem_to_reg, ex_reg_write, ex_is_m_ext;

    // Stage 3 (EX) Outputs
    wire [31:0] ex_result;
    wire [31:0] ex_store_data;
    wire [4:0]  ex_out_rd_addr;