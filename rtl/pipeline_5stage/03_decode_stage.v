`timescale 1ns/1ps

// =============================================================================
// Stage 2: Instruction Decode & Register File (ID)
// =============================================================================
module decode_stage (
    input  wire        clk,
    input  wire        reset_n,

    // From IF/ID pipeline register
    input  wire [31:0] pc_i,
    input  wire [31:0] pc_plus4_i,
    input  wire [31:0] instr_i,

    // Writeback interface from WB stage
    input  wire        wb_reg_write,
    input  wire [4:0]  wb_dest_rd,
    input  wire [31:0] wb_data,

    // Decoded register operands & immediate
    output wire [4:0]  rs1_addr,
    output wire [4:0]  rs2_addr,
    output wire [4:0]  rd_addr,
    output wire [31:0] rdata1,
    output wire [31:0] rdata2,
    output reg  [31:0] imm,

    // Control signals
    output wire [2:0]  alu_op,         // funct3
    output wire        arithsubtype,   // instr[30]
    output wire        immediate_sel,  // 1 if operand B is immediate
    output wire        alu,            // ARITHI or ARITHR
    output wire        lui,
    output wire        auipc,
    output wire        jal,
    output wire        jalr,
    output wire        branch,
    output wire        mem_write,      // STORE
    output wire        mem_to_reg,     // LOAD
    output wire        reg_write,      // Writes back to rd
    output wire        uses_rs1,
    output wire        uses_rs2,
    output wire        is_m_ext,       // RV32M instruction
    output reg         illegal_inst
);

    // Instruction encodings and constants from header
    `include "opcode.vh"

    wire [6:0] opcode = instr_i[6:0];
    wire [2:0] funct3 = instr_i[14:12];
    wire [6:0] funct7 = instr_i[31:25];

    assign rs1_addr     = instr_i[19:15];
    assign rs2_addr     = instr_i[24:20];
    assign rd_addr      = instr_i[11:7];
    assign alu_op       = funct3;
    assign arithsubtype = instr_i[30];

    // =========================================================================
    // Control Signal Decoding
    // =========================================================================
    assign alu           = (opcode == ARITHI) || (opcode == ARITHR);
    assign lui           = (opcode == LUI);
    assign auipc         = (opcode == AUIPC);
    assign jal           = (opcode == JAL);
    assign jalr          = (opcode == JALR);
    assign branch        = (opcode == BRANCH);
    assign mem_write     = (opcode == STORE);
    assign mem_to_reg    = (opcode == LOAD);
    assign immediate_sel = (opcode == JALR)  || (opcode == LOAD) || (opcode == STORE) || (opcode == ARITHI);

    assign reg_write     = (opcode == ARITHI) || (opcode == ARITHR) ||
                           (opcode == LOAD)   || (opcode == LUI)    ||
                           (opcode == AUIPC)  || (opcode == JAL)    || (opcode == JALR);

    assign uses_rs1      = (opcode != LUI) && (opcode != AUIPC) && (opcode != JAL);
    assign uses_rs2      = (opcode == ARITHR) || (opcode == STORE) || (opcode == BRANCH);

    assign is_m_ext      = (opcode == ARITHR) && (funct7 == FUNCT7_M);

    // =========================================================================
    // Immediate Generation
    // =========================================================================
    always @(*) begin
        imm          = 32'h0;
        illegal_inst = 1'b0;
        case (opcode)
            JALR:
                imm = {{20{instr_i[31]}}, instr_i[31:20]};
            BRANCH:
                imm = {{20{instr_i[31]}}, instr_i[7], instr_i[30:25], instr_i[11:8], 1'b0};
            LOAD:
                imm = {{20{instr_i[31]}}, instr_i[31:20]};
            STORE:
                imm = {{20{instr_i[31]}}, instr_i[31:25], instr_i[11:7]};
            ARITHI: begin
                if (funct3 == SLL || funct3 == SR)
                    imm = {27'd0, instr_i[24:20]};
                else
                    imm = {{20{instr_i[31]}}, instr_i[31:20]};
            end
            ARITHR:
                imm = 32'd0;
            LUI:
                imm = {instr_i[31:12], 12'd0};
            AUIPC:
                imm = {instr_i[31:12], 12'd0};
            JAL:
                imm = {{12{instr_i[31]}}, instr_i[19:12], instr_i[20], instr_i[30:21], 1'b0};
            default: begin
                imm          = 32'd0;
                illegal_inst = 1'b1;
            end
        endcase
    end

    // =========================================================================
    // 32-Entry Register File (x0 hardwired to 0)
    // =========================================================================
    reg [31:0] regs [31:1];
    integer i;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            for (i = 1; i < 32; i = i + 1)
                regs[i] <= 32'd0;
        end else if (wb_reg_write && (wb_dest_rd != 5'd0)) begin
            regs[wb_dest_rd] <= wb_data;
        end
    end

    // Read with internal WB bypass for same-cycle RAW hazard
    assign rdata1 = (rs1_addr == 5'd0) ? 32'd0 :
                    (wb_reg_write && (wb_dest_rd == rs1_addr)) ? wb_data :
                    regs[rs1_addr];

    assign rdata2 = (rs2_addr == 5'd0) ? 32'd0 :
                    (wb_reg_write && (wb_dest_rd == rs2_addr)) ? wb_data :
                    regs[rs2_addr];

endmodule
//
