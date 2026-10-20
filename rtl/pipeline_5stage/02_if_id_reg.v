`timescale 1ns/1ps

// =============================================================================
// Pipeline Register: IF -> ID
// =============================================================================
module if_id_reg #(
    parameter [31:0] RESET_ADDR = 32'h0000_0000
)(
    input  wire        clk,
    input  wire        reset_n,
    input  wire        stall,         // Freeze latch on hazard
    input  wire        flush,         // Flush latch (NOP injection)

    input  wire [31:0] pc_i,
    input  wire [31:0] pc_plus4_i,
    input  wire [31:0] instr_i,

    output reg  [31:0] pc_o,
    output reg  [31:0] pc_plus4_o,
    output reg  [31:0] instr_o
);

    localparam [31:0] NOP = 32'h0000_0013; // addi x0, x0, 0

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            pc_o       <= RESET_ADDR;
            pc_plus4_o <= RESET_ADDR + 32'd4;
            instr_o    <= NOP;
        end else if (flush) begin
            pc_o       <= 32'd0;
            pc_plus4_o <= 32'd0;
            instr_o    <= NOP;
        end else if (!stall) begin
            pc_o       <= pc_i;
            pc_plus4_o <= pc_plus4_i;
            instr_o    <= instr_i;
        end
    end

endmodule
