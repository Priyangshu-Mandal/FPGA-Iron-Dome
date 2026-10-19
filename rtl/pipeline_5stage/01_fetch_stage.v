`timescale 1ns/1ps

// =============================================================================
// Stage 1: Instruction Fetch (IF)
// =============================================================================
module fetch_stage #(
    parameter [31:0] RESET_ADDR = 32'h0000_0000
)(
    input  wire        clk,
    input  wire        reset_n,       // Active-low reset
    input  wire        stall_pc,      // Active-high PC freeze
    input  wire        branch_taken,  // Branch / jump target redirect
    input  wire [31:0] branch_target, // Target address computed in EX

    output reg  [31:0] pc_current,    // Program counter for current fetch
    output wire [31:0] pc_plus4,      // PC + 4 sequential address
    output wire [31:0] inst_mem_addr  // Address routed to Instruction Memory
);

    wire [31:0] next_pc = branch_taken ? branch_target : (pc_current + 32'd4);

    assign pc_plus4      = pc_current + 32'd4;
    assign inst_mem_addr = pc_current;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            pc_current <= RESET_ADDR;
        else if (!stall_pc)
            pc_current <= next_pc;
    end

endmodule
