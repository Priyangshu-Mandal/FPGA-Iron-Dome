`timescale 1ns/1ps

// =============================================================================
// Stage 4: Memory Access (MEM)
// =============================================================================
module memory_stage (
    // Inputs from EX/MEM pipeline register
    input  wire [31:0] ex_result_i,
    input  wire [31:0] store_data_i,
    input  wire [4:0]  rd_addr_i,
    input  wire [2:0]  alu_op_i,       // funct3
    input  wire        mem_write_i,
    input  wire        mem_to_reg_i,
    input  wire        reg_write_i,

    // Interface to Data Memory / MMIO Crossbar
    output wire [31:0] dmem_addr_o,
    output reg  [31:0] dmem_wdata_o,
    output reg  [3:0]  dmem_wstrb_o,
    output wire        dmem_we_o,
    output wire        dmem_re_o,
    input  wire [31:0] dmem_rdata_i,

    // Outputs to MEM/WB pipeline register
    output reg  [31:0] mem_rdata_o,    // Formatted load data
    output wire [31:0] alu_result_o,   // Forwarded ALU result
    output wire [4:0]  rd_addr_o,
    output wire        mem_to_reg_o,
    output wire        reg_write_o
);

    // Instruction encodings and constants from header
    `include "opcode.vh"

    assign dmem_addr_o  = ex_result_i;
    assign dmem_we_o    = mem_write_i;
    assign dmem_re_o    = mem_to_reg_i;

    assign alu_result_o = ex_result_i;
    assign rd_addr_o    = rd_addr_i;
    assign mem_to_reg_o = mem_to_reg_i;
    assign reg_write_o  = reg_write_i;

    // =========================================================================
    // 1. Store Data Formatting & Byte Strobe Decoding
    // =========================================================================
    always @(*) begin
        if (mem_write_i) begin
            case (alu_op_i)
                SB: begin
                    dmem_wdata_o = {4{store_data_i[7:0]}};
                    case (ex_result_i[1:0])
                        2'b00:  dmem_wstrb_o = 4'b0001;
                        2'b01:  dmem_wstrb_o = 4'b0010;
                        2'b10:  dmem_wstrb_o = 4'b0100;
                        default:dmem_wstrb_o = 4'b1000;
                    endcase
                end
                SH: begin
                    dmem_wdata_o = {2{store_data_i[15:0]}};
                    dmem_wstrb_o = ex_result_i[1] ? 4'b1100 : 4'b0011;
                end
                SW: begin
                    dmem_wdata_o = store_data_i;
                    dmem_wstrb_o = 4'b1111;
                end
                default: begin
                    dmem_wdata_o = store_data_i;
                    dmem_wstrb_o = 4'b1111;
                end
            endcase
        end else begin
            dmem_wdata_o = 32'd0;
            dmem_wstrb_o = 4'd0;
        end
    end

    // =========================================================================
    // 2. Load Data Alignment & Sign / Zero Extension
    // =========================================================================
    wire [1:0] byte_offset = ex_result_i[1:0];

    always @(*) begin
        case (alu_op_i)
            LB: begin
                case (byte_offset)
                    2'b00: mem_rdata_o = {{24{dmem_rdata_i[7]}},  dmem_rdata_i[7:0]};
                    2'b01: mem_rdata_o = {{24{dmem_rdata_i[15]}}, dmem_rdata_i[15:8]};
                    2'b10: mem_rdata_o = {{24{dmem_rdata_i[23]}}, dmem_rdata_i[23:16]};
                    2'b11: mem_rdata_o = {{24{dmem_rdata_i[31]}}, dmem_rdata_i[31:24]};
                endcase
            end
            LH: begin
                mem_rdata_o = byte_offset[1] ?
                              {{16{dmem_rdata_i[31]}}, dmem_rdata_i[31:16]} :
                              {{16{dmem_rdata_i[15]}}, dmem_rdata_i[15:0]};
            end
            LW: begin
                mem_rdata_o = dmem_rdata_i;
            end
            LBU: begin
                case (byte_offset)
                    2'b00: mem_rdata_o = {24'd0, dmem_rdata_i[7:0]};
                    2'b01: mem_rdata_o = {24'd0, dmem_rdata_i[15:8]};
                    2'b10: mem_rdata_o = {24'd0, dmem_rdata_i[23:16]};
                    2'b11: mem_rdata_o = {24'd0, dmem_rdata_i[31:24]};
                endcase
            end
            LHU: begin
                mem_rdata_o = byte_offset[1] ?
                              {16'd0, dmem_rdata_i[31:16]} :
                              {16'd0, dmem_rdata_i[15:0]};
            end
            default: begin
                mem_rdata_o = dmem_rdata_i;
            end
        endcase
    end

endmodule
