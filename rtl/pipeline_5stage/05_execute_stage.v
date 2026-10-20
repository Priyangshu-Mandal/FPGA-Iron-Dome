`timescale 1ns/1ps

// =============================================================================
// Stage 3: Execute (EX)
// =============================================================================
module execute_stage (
    input  wire        clk,
    input  wire        reset_n,

    // From ID/EX pipeline register
    input  wire [31:0] pc_i,
    input  wire [31:0] pc_plus4_i,
    input  wire [31:0] rdata1_i,
    input  wire [31:0] rdata2_i,
    input  wire [31:0] imm_i,
    input  wire [4:0]  rs1_addr_i,
    input  wire [4:0]  rs2_addr_i,
    input  wire [4:0]  rd_addr_i,

    input  wire [2:0]  alu_op_i,
    input  wire        arithsubtype_i,
    input  wire        immediate_sel_i,
    input  wire        alu_i,
    input  wire        lui_i,
    input  wire        auipc_i,
    input  wire        jal_i,
    input  wire        jalr_i,
    input  wire        branch_i,
    input  wire        mem_write_i,
    input  wire        mem_to_reg_i,
    input  wire        reg_write_i,
    input  wire        is_m_ext_i,

    // Forwarding inputs from MEM and WB stages
    input  wire [1:0]  fwd_sel_a,      // 00=rdata1, 10=MEM, 01=WB
    input  wire [1:0]  fwd_sel_b,      // 00=rdata2, 10=MEM, 01=WB
    input  wire [31:0] fwd_data_mem,
    input  wire [31:0] fwd_data_wb,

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
    input  wire [31:0] div_result,

    // Outputs to EX/MEM register and Fetch stage
    output reg  [31:0] ex_result,
    output wire [31:0] store_data,     // Forwarded rs2 value for memory store
    output wire [4:0]  rd_addr_o,
    output wire [2:0]  alu_op_o,
    output wire        mem_write_o,
    output wire        mem_to_reg_o,
    output wire        reg_write_o,

    output wire        branch_taken,
    output wire [31:0] branch_target,
    output wire        ex_stall        // Multi-cycle stall request
);

    // Instruction encodings and constants from header
    `include "opcode.vh"

    // =========================================================================
    // 1. Operand Forwarding Muxes