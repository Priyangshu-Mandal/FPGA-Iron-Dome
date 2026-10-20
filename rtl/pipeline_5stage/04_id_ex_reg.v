`timescale 1ns/1ps

// =============================================================================
// Pipeline Register: ID -> EX
// =============================================================================
module id_ex_reg (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        stall,
    input  wire        flush,

    // Datapath inputs from ID
    input  wire [31:0] pc_i,
    input  wire [31:0] pc_plus4_i,
    input  wire [31:0] rdata1_i,
    input  wire [31:0] rdata2_i,
    input  wire [31:0] imm_i,
    input  wire [4:0]  rs1_addr_i,
    input  wire [4:0]  rs2_addr_i,
    input  wire [4:0]  rd_addr_i,

    // Control inputs from ID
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

    // Outputs to EX stage
    output reg  [31:0] pc_o,
    output reg  [31:0] pc_plus4_o,
    output reg  [31:0] rdata1_o,
    output reg  [31:0] rdata2_o,
    output reg  [31:0] imm_o,
    output reg  [4:0]  rs1_addr_o,
    output reg  [4:0]  rs2_addr_o,
    output reg  [4:0]  rd_addr_o,

    output reg  [2:0]  alu_op_o,
    output reg  [2:0]  funct3_o,
    output reg         arithsubtype_o,
    output reg         immediate_sel_o,
    output reg         alu_o,
    output reg         lui_o,
    output reg         auipc_o,
    output reg         jal_o,
    output reg         jalr_o,
    output reg         branch_o,
    output reg         mem_write_o,
    output reg         mem_to_reg_o,
    output reg         reg_write_o,
    output reg         is_m_ext_o
);

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            pc_o            <= 32'd0;
            pc_plus4_o      <= 32'd0;
            rdata1_o        <= 32'd0;
            rdata2_o        <= 32'd0;
            imm_o           <= 32'd0;
            rs1_addr_o      <= 5'd0;
            rs2_addr_o      <= 5'd0;
            rd_addr_o       <= 5'd0;
            alu_op_o        <= 3'd0;
            funct3_o        <= 3'd0;
            arithsubtype_o  <= 1'b0;
            immediate_sel_o <= 1'b0;
            alu_o           <= 1'b0;
            lui_o           <= 1'b0;
            auipc_o         <= 1'b0;
            jal_o           <= 1'b0;
            jalr_o          <= 1'b0;
            branch_o        <= 1'b0;
            mem_write_o     <= 1'b0;
            mem_to_reg_o    <= 1'b0;
            reg_write_o     <= 1'b0;
            is_m_ext_o      <= 1'b0;
        end else if (flush) begin
            pc_o            <= 32'd0;
            pc_plus4_o      <= 32'd0;
            rdata1_o        <= 32'd0;
            rdata2_o        <= 32'd0;
            imm_o           <= 32'd0;
            rs1_addr_o      <= 5'd0;
            rs2_addr_o      <= 5'd0;
            rd_addr_o       <= 5'd0;
            alu_op_o        <= 3'd0;
            funct3_o        <= 3'd0;
            arithsubtype_o  <= 1'b0;
            immediate_sel_o <= 1'b0;
            alu_o           <= 1'b0;
            lui_o           <= 1'b0;
            auipc_o         <= 1'b0;
            jal_o           <= 1'b0;
            jalr_o          <= 1'b0;
            branch_o        <= 1'b0;
            mem_write_o     <= 1'b0;
            mem_to_reg_o    <= 1'b0;
            reg_write_o     <= 1'b0;
            is_m_ext_o      <= 1'b0;
        end else if (!stall) begin
            pc_o            <= pc_i;
            pc_plus4_o      <= pc_plus4_i;
            rdata1_o        <= rdata1_i;
            rdata2_o        <= rdata2_i;
            imm_o           <= imm_i;
            rs1_addr_o      <= rs1_addr_i;
            rs2_addr_o      <= rs2_addr_i;
            rd_addr_o       <= rd_addr_i;
            alu_op_o        <= alu_op_i;
            funct3_o        <= alu_op_i;
            arithsubtype_o  <= arithsubtype_i;
            immediate_sel_o <= immediate_sel_i;
            alu_o           <= alu_i;
            lui_o           <= lui_i;
            auipc_o         <= auipc_i;
            jal_o           <= jal_i;
            jalr_o          <= jalr_i;
            branch_o        <= branch_i;
            mem_write_o     <= mem_write_i;
            mem_to_reg_o    <= mem_to_reg_i;
            reg_write_o     <= reg_write_i;
            is_m_ext_o      <= is_m_ext_i;
        end
    end

endmodule
