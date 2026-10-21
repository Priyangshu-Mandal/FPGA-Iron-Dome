`timescale 1ns/1ps

// =============================================================================
// Stage 5: Writeback (WB)
// =============================================================================
module wb_stage (
    // Inputs from MEM/WB pipeline register
    input  wire [31:0] mem_rdata_i,
    input  wire [31:0] alu_result_i,
    input  wire [4:0]  rd_addr_i,
    input  wire        mem_to_reg_i,
    input  wire        reg_write_i,

    // Writeback outputs routed to Stage 2 (ID) Register File and Hazard Unit
    output wire        wb_reg_write_o,
    output wire [4:0]  wb_dest_rd_o,
    output wire [31:0] wb_data_o
);

    assign wb_reg_write_o = reg_write_i;
    assign wb_dest_rd_o   = rd_addr_i;
    assign wb_data_o      = mem_to_reg_i ? mem_rdata_i : alu_result_i;

endmodule
