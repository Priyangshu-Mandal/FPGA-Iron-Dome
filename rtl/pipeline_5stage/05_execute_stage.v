`timescale 1ns/1ps

// =============================================================================
// Stage 3: Execute (EX)
// =============================================================================
module execute_stage (
    input  wire        clk,
    input  wire        reset_n,

    // From ID/EX pipeline register
    input  wire [31:0] pc_i,
    input  wire [31:0] pc_plus4_i,
    input  wire [31:0] rdata1_i,
    input  wire [31:0] rdata2_i,
    input  wire [31:0] imm_i,
    input  wire [4:0]  rs1_addr_i,
    input  wire [4:0]  rs2_addr_i,
    input  wire [4:0]  rd_addr_i,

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

    // Forwarding inputs from MEM and WB stages
    input  wire [1:0]  fwd_sel_a,      // 00=rdata1, 10=MEM, 01=WB
    input  wire [1:0]  fwd_sel_b,      // 00=rdata2, 10=MEM, 01=WB
    input  wire [31:0] fwd_data_mem,
    input  wire [31:0] fwd_data_wb,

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
    input  wire [31:0] div_result,

    // Outputs to EX/MEM register and Fetch stage
    output reg  [31:0] ex_result,
    output wire [31:0] store_data,     // Forwarded rs2 value for memory store
    output wire [4:0]  rd_addr_o,
    output wire [2:0]  alu_op_o,
    output wire        mem_write_o,
    output wire        mem_to_reg_o,
    output wire        reg_write_o,

    output wire        branch_taken,
    output wire [31:0] branch_target,
    output wire        ex_stall        // Multi-cycle stall request
);

    // Instruction encodings and constants from header
    `include "opcode.vh"

    // =========================================================================
    // 1. Operand Forwarding Muxes
    // =========================================================================
    wire [31:0] op_a_fwd = (fwd_sel_a == 2'b10) ? fwd_data_mem :
                           (fwd_sel_a == 2'b01) ? fwd_data_wb  : rdata1_i;

    wire [31:0] op_b_fwd = (fwd_sel_b == 2'b10) ? fwd_data_mem :
                           (fwd_sel_b == 2'b01) ? fwd_data_wb  : rdata2_i;

    assign store_data = op_b_fwd;

    wire [31:0] alu_in_a = op_a_fwd;
    wire [31:0] alu_in_b = immediate_sel_i ? imm_i : op_b_fwd;

    // =========================================================================
    // 2. Integer ALU
    // =========================================================================
    reg [31:0] alu_out;
    wire signed [31:0] signed_a = alu_in_a;
    wire signed [31:0] signed_b = alu_in_b;

    always @(*) begin
        if (mem_write_i || mem_to_reg_i) begin
            alu_out = alu_in_a + alu_in_b; // Effective address calculation is always addition
        end else begin
            case (alu_op_i)
                ADD: begin
                    if (arithsubtype_i && !immediate_sel_i)
                        alu_out = alu_in_a - alu_in_b; // SUB
                    else
                        alu_out = alu_in_a + alu_in_b; // ADD / ADDI
                end
                SLL:
                    alu_out = alu_in_a << alu_in_b[4:0];
                SLT:
                    alu_out = (signed_a < signed_b) ? 32'd1 : 32'd0;
                SLTU:
                    alu_out = (alu_in_a < alu_in_b) ? 32'd1 : 32'd0;
                XOR:
                    alu_out = alu_in_a ^ alu_in_b;
                SR: begin
                    if (arithsubtype_i)
                        alu_out = $signed(alu_in_a) >>> alu_in_b[4:0]; // SRA / SRAI
                    else
                        alu_out = alu_in_a >> alu_in_b[4:0];           // SRL / SRLI
                end
                OR:
                    alu_out = alu_in_a | alu_in_b;
                AND:
                    alu_out = alu_in_a & alu_in_b;
                default:
                    alu_out = 32'd0;
            endcase
        end
    end

    // =========================================================================
    // 3. Branch Condition Evaluation & Target Calculation
    // =========================================================================
    reg branch_cond;
    always @(*) begin
        case (alu_op_i)
             BEQ:  branch_cond = (op_a_fwd == op_b_fwd);
             BNE:  branch_cond = (op_a_fwd != op_b_fwd);
            BLT:  branch_cond = (signed_a < signed_b);  // Signed comparison
             BGE:  branch_cond = (signed_a >= signed_b); // Signed comparison
             BLTU: branch_cond = (op_a_fwd < op_b_fwd);   // Unsigned comparison
             BGEU: branch_cond = (op_a_fwd >= op_b_fwd);  // Unsigned comparison
             default: branch_cond = 1'b0;
         endcase
    end

    assign branch_taken  = (branch_i && branch_cond) || jal_i || jalr_i;
    assign branch_target = jalr_i ? ((op_a_fwd + imm_i) & ~32'd1) : (pc_i + imm_i);

    // =========================================================================
    // 4. RV32M Multiplier / Divider Accelerator Integration
    // =========================================================================
    wire is_mul = is_m_ext_i && (alu_op_i == F3_MUL || alu_op_i == F3_MULH || alu_op_i == F3_MULHSU || alu_op_i == F3_MULHU);
    wire is_div = is_m_ext_i && (alu_op_i == F3_DIV || alu_op_i == F3_DIVU || alu_op_i == F3_REM    || alu_op_i == F3_REMU);

    // Pipelined DSP48E1 latency is 3 cycles for full 32x32 signed/unsigned product.
    // For small immediate constants and shift-add bypass candidates, future revisions
    // can evaluate early-out bypass in decode to save cycles on simple loops.
    wire is_power_of_two_b = (op_b_fwd != 32'd0) && ((op_b_fwd & (op_b_fwd - 32'd1)) == 32'd0);

    reg m_started;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            m_started <= 1'b0;
        else if (mul_done || div_done)
            m_started <= 1'b0;
        else if (is_mul || is_div)
            m_started <= 1'b1;
        else
            m_started <= 1'b0;
    end

    assign mul_start = is_mul && !m_started;
    assign mul_f3    = alu_op_i;
    assign mul_a     = op_a_fwd;
    assign mul_b     = op_b_fwd;

    assign div_start = is_div && !m_started;
    assign div_f3    = alu_op_i;
    assign div_a     = op_a_fwd;
    assign div_b     = op_b_fwd;

    // Multi-Cycle Execution Synchronization (Fix: 3-cycle DSP latency):
    // Holds start strobe active only during cycle 0 (m_started == 0).
    // Asserts ex_stall until 3-cycle DSP multiplier or 33-cycle divider finishes.
    // -------------------------------------------------------------------------
    wire mul_busy       = is_mul && !mul_done;
    wire div_busy_stall = is_div && !div_done;
    assign ex_stall = mul_busy || div_busy_stall;

    // =========================================================================
    // 5. Result Selection Multiplexer
    // =========================================================================
    always @(*) begin
        if (jal_i || jalr_i)
            ex_result = pc_plus4_i;
        else if (lui_i)
            ex_result = imm_i;
        else if (auipc_i)
            ex_result = pc_i + imm_i;
        else if (is_mul)
            ex_result = mul_result;
        else if (is_div)
            ex_result = div_result;
        else
            ex_result = alu_out;
    end

    // Pass-through control outputs
    assign rd_addr_o    = rd_addr_i;
    assign alu_op_o     = alu_op_i;
    assign mem_write_o  = mem_write_i;
    assign mem_to_reg_o = mem_to_reg_i;
    assign reg_write_o  = reg_write_i;

endmodule
