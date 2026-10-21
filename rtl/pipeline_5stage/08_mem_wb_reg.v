`timescale 1ns/1ps

// =============================================================================
// Pipeline Register: MEM -> WB
// =============================================================================
module mem_wb_reg (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        stall,

    // Inputs from MEM stage
    input  wire [31:0] mem_rdata_i,
    input  wire [31:0] alu_result_i,
    input  wire [4:0]  rd_addr_i,
    input  wire        mem_to_reg_i,
    input  wire        reg_write_i,

    // Outputs to WB stage
    output reg  [31:0] mem_rdata_o,
    output reg  [31:0] alu_result_o,
    output reg  [4:0]  rd_addr_o,
    output reg         mem_to_reg_o,
    output reg         reg_write_o
);

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            mem_rdata_o  <= 32'd0;
            alu_result_o <= 32'd0;
            rd_addr_o    <= 5'd0;
            mem_to_reg_o <= 1'b0;
            reg_write_o  <= 1'b0;
        end else if (!stall) begin
            mem_rdata_o  <= mem_rdata_i;
            alu_result_o <= alu_result_i;
            rd_addr_o    <= rd_addr_i;
            mem_to_reg_o <= mem_to_reg_i;
            reg_write_o  <= reg_write_i;
        end
    end

endmodule