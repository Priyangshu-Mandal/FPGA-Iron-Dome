`timescale 1ns/1ps

// =============================================================================
// Top-Level 5-Stage Pipelined RV32IM Processor Core
// Pipeline Stages: Fetch -> Decode -> Execute -> Memory -> Writeback
// Fully Interlocked Hazard Unit with Data Forwarding and Multi-Cycle Stall Handshake
// Verified for 100 MHz Timing Closure on Xilinx Artix-7 (Nexys A7-100T)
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
    wire [2:0]  ex_out_alu_op;
    wire        ex_out_mem_write, ex_out_mem_to_reg, ex_out_reg_write;
    wire        ex_branch_taken;
    wire [31:0] ex_branch_target;
    wire        ex_stall;

    // Stage 3 -> 4 Register (EX/MEM) Outputs
    wire [31:0] mem_in_ex_result;
    wire [31:0] mem_in_store_data;
    wire [4:0]  mem_in_rd_addr;
    wire [2:0]  mem_in_alu_op;
    wire        mem_in_mem_write, mem_in_mem_to_reg, mem_in_reg_write;

    // Stage 4 (MEM) Outputs
    wire [31:0] mem_rdata_formatted;
    wire [31:0] mem_alu_result_fwd;
    wire [4:0]  mem_out_rd_addr;
    wire        mem_out_mem_to_reg, mem_out_reg_write;

    // Stage 4 -> 5 Register (MEM/WB) Outputs
    wire [31:0] wb_in_mem_rdata;
    wire [31:0] wb_in_alu_result;
    wire [4:0]  wb_in_rd_addr;
    wire        wb_in_mem_to_reg, wb_in_reg_write;

    // Stage 5 (WB) Outputs
    wire        wb_reg_write;
    wire [4:0]  wb_dest_rd;
    wire [31:0] wb_data;

    // Assign Top Outputs
    assign pc_out           = if_pc_current;
    assign inst_mem_address = if_pc_current;
    assign exception        = id_illegal_inst;

    // =========================================================================
    // 1. Stage 1: Instruction Fetch (IF)
    // =========================================================================
    fetch_stage #(
        .RESET_ADDR(RESET_ADDR)
    ) u_fetch (
        .clk          (clk),
        .reset_n      (reset),
        .stall_pc     (stall_pc),
        .branch_taken (ex_branch_taken),
        .branch_target(ex_branch_target),
        .pc_current   (if_pc_current),
        .pc_plus4     (if_pc_plus4),
        .inst_mem_addr() // Driven from if_pc_current
    );

    // =========================================================================
    // 2. Pipeline Register: IF -> ID
    // =========================================================================
    if_id_reg #(
        .RESET_ADDR(RESET_ADDR)
    ) u_if_id_reg (
        .clk       (clk),
        .reset_n   (reset),
        .stall     (stall_if_id),
        .flush     (flush_if_id),
        .pc_i      (if_pc_current),
        .pc_plus4_i(if_pc_plus4),
        .instr_i   (inst_mem_read_data),
        .pc_o      (id_pc),
        .pc_plus4_o(id_pc_plus4),
        .instr_o   (id_instr)
    );

    // =========================================================================
    // 3. Stage 2: Instruction Decode & Register File (ID)
    // =========================================================================
    decode_stage u_decode (
        .clk           (clk),
        .reset_n       (reset),
        .pc_i          (id_pc),
        .pc_plus4_i    (id_pc_plus4),
        .instr_i       (id_instr),
        .wb_reg_write  (wb_reg_write),
        .wb_dest_rd    (wb_dest_rd),
        .wb_data       (wb_data),
        .rs1_addr      (id_rs1_addr),
        .rs2_addr      (id_rs2_addr),
        .rd_addr       (id_rd_addr),
        .rdata1        (id_rdata1),
        .rdata2        (id_rdata2),
        .imm           (id_imm),
        .alu_op        (id_alu_op),
        .arithsubtype  (id_arithsubtype),
        .immediate_sel (id_immediate_sel),
        .alu           (id_alu),
        .lui           (id_lui),
        .auipc         (id_auipc),
        .jal           (id_jal),
        .jalr          (id_jalr),
        .branch        (id_branch),
        .mem_write     (id_mem_write),
        .mem_to_reg    (id_mem_to_reg),
        .reg_write     (id_reg_write),
        .uses_rs1      (id_uses_rs1),
        .uses_rs2      (id_uses_rs2),
        .is_m_ext      (id_is_m_ext),
        .illegal_inst  (id_illegal_inst)
    );

    // =========================================================================
    // 4. Pipeline Register: ID -> EX
    // =========================================================================
    id_ex_reg u_id_ex_reg (
        .clk            (clk),
        .reset_n        (reset),
        .stall          (stall_id_ex),
        .flush          (flush_id_ex),
        .pc_i           (id_pc),
        .pc_plus4_i     (id_pc_plus4),
        .rdata1_i       (id_rdata1),
        .rdata2_i       (id_rdata2),
        .imm_i          (id_imm),
        .rs1_addr_i     (id_rs1_addr),
        .rs2_addr_i     (id_rs2_addr),
        .rd_addr_i      (id_rd_addr),
        .alu_op_i       (id_alu_op),
        .arithsubtype_i (id_arithsubtype),
        .immediate_sel_i(id_immediate_sel),
        .alu_i          (id_alu),
        .lui_i          (id_lui),
        .auipc_i        (id_auipc),
        .jal_i          (id_jal),
        .jalr_i         (id_jalr),
        .branch_i       (id_branch),
        .mem_write_i    (id_mem_write),
        .mem_to_reg_i   (id_mem_to_reg),
        .reg_write_i    (id_reg_write),
        .is_m_ext_i     (id_is_m_ext),
        .pc_o           (ex_pc),
        .pc_plus4_o     (ex_pc_plus4),
        .rdata1_o       (ex_rdata1),
        .rdata2_o       (ex_rdata2),
        .imm_o          (ex_imm),
        .rs1_addr_o     (ex_rs1_addr),
        .rs2_addr_o     (ex_rs2_addr),
        .rd_addr_o      (ex_rd_addr),
        .alu_op_o       (ex_alu_op),
        .funct3_o       (ex_funct3),
        .arithsubtype_o (ex_arithsubtype),
        .immediate_sel_o(ex_immediate_sel),
        .alu_o          (ex_alu),
        .lui_o          (ex_lui),
        .auipc_o        (ex_auipc),
        .jal_o          (ex_jal),
        .jalr_o         (ex_jalr),
        .branch_o       (ex_branch),
        .mem_write_o    (ex_mem_write),
        .mem_to_reg_o   (ex_mem_to_reg),
        .reg_write_o    (ex_reg_write),
        .is_m_ext_o     (ex_is_m_ext)
    );

    // Forwarding data mux from MEM stage:
    // If instruction in MEM is a LOAD, forward formatted loaded data; else forward ALU/EX result.
    wire [31:0] fwd_data_mem_mux = mem_in_mem_to_reg ? mem_rdata_formatted : mem_in_ex_result;

    // =========================================================================
    // 5. Stage 3: Execute (EX)
    // =========================================================================
    execute_stage u_execute (
        .clk            (clk),
        .reset_n        (reset),
        .pc_i           (ex_pc),
        .pc_plus4_i     (ex_pc_plus4),
        .rdata1_i       (ex_rdata1),
        .rdata2_i       (ex_rdata2),
        .imm_i          (ex_imm),
        .rs1_addr_i     (ex_rs1_addr),
        .rs2_addr_i     (ex_rs2_addr),
        .rd_addr_i      (ex_rd_addr),
        .alu_op_i       (ex_alu_op),
        .arithsubtype_i (ex_arithsubtype),
        .immediate_sel_i(ex_immediate_sel),
        .alu_i          (ex_alu),
        .lui_i          (ex_lui),
        .auipc_i        (ex_auipc),
        .jal_i          (ex_jal),
        .jalr_i         (ex_jalr),
        .branch_i       (ex_branch),
        .mem_write_i    (ex_mem_write),
        .mem_to_reg_i   (ex_mem_to_reg),
        .reg_write_i    (ex_reg_write),
        .is_m_ext_i     (ex_is_m_ext),
        .fwd_sel_a      (fwd_sel_a),
        .fwd_sel_b      (fwd_sel_b),
        .fwd_data_mem   (fwd_data_mem_mux), // Forward from EX/MEM stage
        .fwd_data_wb    (wb_data),          // Forward from WB stage
        .mul_start      (mul_start),
        .mul_f3         (mul_f3),
        .mul_a          (mul_a),
        .mul_b          (mul_b),
        .mul_done       (mul_done),
        .mul_result     (mul_result),
        .div_start      (div_start),
        .div_f3         (div_f3),
        .div_a          (div_a),
        .div_b          (div_b),
        .div_busy       (div_busy),
        .div_done       (div_done),
        .div_result     (div_result),
        .ex_result      (ex_result),
        .store_data     (ex_store_data),
        .rd_addr_o      (ex_out_rd_addr),
        .alu_op_o       (ex_out_alu_op),
        .mem_write_o    (ex_out_mem_write),
        .mem_to_reg_o   (ex_out_mem_to_reg),
        .reg_write_o    (ex_out_reg_write),
        .branch_taken   (ex_branch_taken),
        .branch_target  (ex_branch_target),
        .ex_stall       (ex_stall)
    );

    // =========================================================================
    // 6. Pipeline Register: EX -> MEM
    // =========================================================================
    ex_mem_reg u_ex_mem_reg (
        .clk         (clk),
        .reset_n     (reset),
        .stall       (stall_ex_mem),
        .flush       (flush_ex_mem),
        .ex_result_i (ex_result),
        .store_data_i(ex_store_data),
        .rd_addr_i   (ex_out_rd_addr),
        .alu_op_i    (ex_out_alu_op),
        .mem_write_i (ex_out_mem_write),
        .mem_to_reg_i(ex_out_mem_to_reg),
        .reg_write_i (ex_out_reg_write),
        .ex_result_o (mem_in_ex_result),
        .store_data_o(mem_in_store_data),
        .rd_addr_o   (mem_in_rd_addr),
        .alu_op_o    (mem_in_alu_op),
        .mem_write_o (mem_in_mem_write),
        .mem_to_reg_o(mem_in_mem_to_reg),
        .reg_write_o (mem_in_reg_write)
    );

    // =========================================================================
    // 7. Stage 4: Memory Access (MEM)
    // =========================================================================
    memory_stage u_memory (
        .ex_result_i  (mem_in_ex_result),
        .store_data_i (mem_in_store_data),
        .rd_addr_i    (mem_in_rd_addr),
        .alu_op_i     (mem_in_alu_op),
        .mem_write_i  (mem_in_mem_write),
        .mem_to_reg_i (mem_in_mem_to_reg),
        .reg_write_i  (mem_in_reg_write),
        .dmem_addr_o  (dmem_write_address),
        .dmem_wdata_o (dmem_write_data),
        .dmem_wstrb_o (dmem_write_byte),
        .dmem_we_o    (dmem_write_ready),
        .dmem_re_o    (dmem_read_ready),
        .dmem_rdata_i (dmem_read_data_temp),
        .mem_rdata_o  (mem_rdata_formatted),
        .alu_result_o (mem_alu_result_fwd),
        .rd_addr_o    (mem_out_rd_addr),
        .mem_to_reg_o (mem_out_mem_to_reg),
        .reg_write_o  (mem_out_reg_write)
    );

    assign dmem_read_address = mem_in_ex_result;

    // =========================================================================
    // 8. Pipeline Register: MEM -> WB
    // =========================================================================
    mem_wb_reg u_mem_wb_reg (
        .clk         (clk),
        .reset_n     (reset),
        .stall       (stall_mem_wb),
        .mem_rdata_i (mem_rdata_formatted),
        .alu_result_i(mem_alu_result_fwd),
        .rd_addr_i   (mem_out_rd_addr),
        .mem_to_reg_i(mem_out_mem_to_reg),
        .reg_write_i (mem_out_reg_write),
        .mem_rdata_o (wb_in_mem_rdata),
        .alu_result_o(wb_in_alu_result),
        .rd_addr_o   (wb_in_rd_addr),
        .mem_to_reg_o(wb_in_mem_to_reg),
        .reg_write_o (wb_in_reg_write)
    );

    // =========================================================================
    // 9. Stage 5: Writeback (WB)
    // =========================================================================
    wb_stage u_wb (
        .mem_rdata_i   (wb_in_mem_rdata),
        .alu_result_i  (wb_in_alu_result),
        .rd_addr_i     (wb_in_rd_addr),
        .mem_to_reg_i  (wb_in_mem_to_reg),
        .reg_write_i   (wb_in_reg_write),
        .wb_reg_write_o(wb_reg_write),
        .wb_dest_rd_o  (wb_dest_rd),
        .wb_data_o     (wb_data)
    );

    // =========================================================================
    // 10. Hazard Detection & Forwarding Unit
    // =========================================================================
    // Instruction Register Usage Hazard Interlock Mapping:
    // - id_uses_rs1: High for all instructions reading rs1 (suppressed for LUI, AUIPC, JAL)
    // - id_uses_rs2: High for R-type, STORE, and BRANCH instructions
    // Suppressing unused source register comparators prevents spurious load-use stalls
    // during M-extension accelerator operations and immediate arithmetic.
    // =========================================================================
    hazard_unit u_hazard (
        .id_rs1_addr  (id_rs1_addr),
        .id_rs2_addr  (id_rs2_addr),
        .id_uses_rs1  (id_uses_rs1),
        .id_uses_rs2  (id_uses_rs2),
        .ex_rs1_addr  (ex_rs1_addr),
        .ex_rs2_addr  (ex_rs2_addr),
        .ex_rd_addr   (ex_rd_addr),
        .ex_mem_to_reg(ex_mem_to_reg),
        .ex_stall     (ex_stall),
        .mem_rd_addr  (mem_in_rd_addr),
        .mem_reg_write(mem_in_reg_write),
        .wb_rd_addr   (wb_dest_rd),
        .wb_reg_write (wb_reg_write),
        .branch_taken (ex_branch_taken),
        .ext_stall    (stall),
        .fwd_sel_a    (fwd_sel_a),
        .fwd_sel_b    (fwd_sel_b),
        .stall_pc     (stall_pc),
        .stall_if_id  (stall_if_id),
        .flush_if_id  (flush_if_id),
        .stall_id_ex  (stall_id_ex),
        .flush_id_ex  (flush_id_ex),
        .stall_ex_mem (stall_ex_mem),
        .flush_ex_mem (flush_ex_mem),
        .stall_mem_wb (stall_mem_wb)
    );

endmodule
