`timescale 1ns/1ps

// =============================================================================
// Module: instr_mem & data_mem (FPGA BRAM & Simulation Model)
// Purpose: Canonical 4KB Instruction & Data Memories for RV32IM core
// =============================================================================

// -----------------------------------------------------------------------------
// MEM_FILE is the *basename only* (no directory) on purpose:
//   - Synthesis: Vivado resolves a bare filename against the Memory Files
//     added to the project (mem/imem.hex is in the project as "Memory File").
//     A relative path with a directory ("mem/imem.hex") is resolved against
//     the synthesis run directory (IronDome_Project.runs/synth_1), does not
//     exist there, and fails with Synth 8-4445 -> the ROM silently becomes
//     all-NOPs and the CPU boots with no program.
//   - Simulation: Vivado exports all Memory Files into the xsim working
//     directory, so a bare filename is found there as well.
// -----------------------------------------------------------------------------
module instr_mem #(
    parameter MEM_FILE = "imem.hex",
    parameter WORDS    = 1024
)(
    input  wire        clk,
    input  wire [31:0] pc,     // byte address
    output wire [31:0] instr
);
    (* ram_style = "block" *)
    reg [31:0] imem [0:WORDS-1];

    integer i;
    integer f;
    initial begin
        for (i = 0; i < WORDS; i = i + 1)
            imem[i] = 32'h0000_0013; // NOP (addi x0, x0, 0)
        if (MEM_FILE != "") begin
            `ifndef SYNTHESIS
            f = $fopen(MEM_FILE, "r");
            if (f != 0) begin
                $fclose(f);
                $readmemh(MEM_FILE, imem);
            end else begin
                $readmemh({"mem/", MEM_FILE}, imem);
            end
            `else
            $readmemh(MEM_FILE, imem);
            `endif
        end
    end

    // Word address: pc[11:2] (word aligned)
    assign instr = (pc[11:2] < WORDS) ? imem[pc[11:2]] : 32'h0000_0013;
endmodule

module data_mem #(
    parameter MEM_FILE = "dmem.hex",   // basename only, see note above
    parameter WORDS    = 1024
)(
    input  wire        clk,
    input  wire        re,
    input  wire [31:0] raddr,   // byte address
    output wire [31:0] rdata,
    input  wire        we,
    input  wire [31:0] waddr,   // byte address
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb
);
    (* ram_style = "block" *)
    reg [31:0] dmem [0:WORDS-1];

    integer i;
    integer f;
    initial begin
        for (i = 0; i < WORDS; i = i + 1)
            dmem[i] = 32'd0;
        if (MEM_FILE != "") begin
            `ifndef SYNTHESIS
            f = $fopen(MEM_FILE, "r");
            if (f != 0) begin
                $fclose(f);
                $readmemh(MEM_FILE, dmem);
            end else begin
                $readmemh({"mem/", MEM_FILE}, dmem);
            end
            `else
            $readmemh(MEM_FILE, dmem);
            `endif
        end
    end

    wire [9:0] rindex = raddr[11:2];
    wire [9:0] windex = waddr[11:2];

    // Separate synchronous write clock domain from continuous read assignments
    // to ensure Vivado infers clean True Dual-Port Block RAM without multi-driven port warnings.
    assign rdata = (re && (rindex < WORDS)) ? dmem[rindex] : 32'd0;

    always @(posedge clk) begin
        if (we && (windex < WORDS)) begin
            if (wstrb[0]) dmem[windex][7:0]   <= wdata[7:0];
            if (wstrb[1]) dmem[windex][15:8]  <= wdata[15:8];
            if (wstrb[2]) dmem[windex][23:16] <= wdata[23:16];
            if (wstrb[3]) dmem[windex][31:24] <= wdata[31:24];
        end
    end
endmodule

