`timescale 1ns/1ps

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