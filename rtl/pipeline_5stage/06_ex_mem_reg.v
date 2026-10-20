`timescale 1ns/1ps

// =============================================================================
// Pipeline Register: EX -> MEM
// =============================================================================
module ex_mem_reg (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        stall,
    input  wire        flush,

    // Inputs from EX stage
    input  wire [31:0] ex_result_i,
    input  wire [31:0] store_data_i,
    input  wire [4:0]  rd_addr_i,
    input  wire [2:0]  alu_op_i,
    input  wire        mem_write_i,
    input  wire        mem_to_reg_i,
    input  wire        reg_write_i,

    // Outputs to MEM stage
    output reg  [31:0] ex_result_o,
    output reg  [31:0] store_data_o,
    output reg  [4:0]  rd_addr_o,
    output reg  [2:0]  alu_op_o,
    output reg         mem_write_o,
    output reg         mem_to_reg_o,
    output reg         reg_write_o
);

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            ex_result_o  <= 32'd0;
            store_data_o <= 32'd0;
            rd_addr_o    <= 5'd0;
            alu_op_o     <= 3'd0;
            mem_write_o  <= 1'b0;
            mem_to_reg_o <= 1'b0;
            reg_write_o  <= 1'b0;
        end else if (flush) begin
            ex_result_o  <= 32'd0;
            store_data_o <= 32'd0;
            rd_addr_o    <= 5'd0;
            alu_op_o     <= 3'd0;
            mem_write_o  <= 1'b0;
            mem_to_reg_o <= 1'b0;
            reg_write_o  <= 1'b0;
        end else if (!stall) begin
            ex_result_o  <= ex_result_i;
            store_data_o <= store_data_i;
            rd_addr_o    <= rd_addr_i;
            alu_op_o     <= alu_op_i;
            mem_write_o  <= mem_write_i;
            mem_to_reg_o <= mem_to_reg_i;
            reg_write_o  <= reg_write_i;
        end
    end

endmodule
