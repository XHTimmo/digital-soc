/* verilator lint_off DECLFILENAME */
module scpu (
  input  logic       clk,
  input  logic       rst_n,
  input  logic       en,
  input  logic [4:0] button,
  input  logic [7:0] sw,
  output logic [7:0] led,
  output logic [7:0] seg8,
  output logic [7:0] imem_addr,
  input  logic [7:0] imem_data,
  output logic [7:0] pc_dbg,
  output logic [7:0] instr_dbg,
  output logic [7:0] jmp_dbg,
  output logic [7:0] r0_dbg,
  output logic [7:0] r1_dbg,
  output logic [7:0] r2_dbg,
  output logic [7:0] r3_dbg
);
  logic [7:0] pc;
  logic [7:0] gpr [0:3];
  logic [7:0] instr;

  logic [1:0] op;
  logic [1:0] rd;
  logic [1:0] rs1;
  logic [1:0] rs2;
  logic [1:0] shift2;
  logic [1:0] imm2;
  logic [3:0] branch_off;
  logic [7:0] branch_delta;
  logic       io_rw;
  logic [2:0] io_dev;

  assign instr = imem_data;
  assign imem_addr = pc;
  assign op = instr[7:6];
  assign rd = instr[5:4];
  assign rs1 = instr[3:2];
  assign rs2 = instr[1:0];
  assign shift2 = instr[3:2];
  assign imm2 = instr[1:0];
  assign branch_off = instr[5:2];
  assign branch_delta = {{4{branch_off[3]}}, branch_off};
  assign io_rw = instr[3];
  assign io_dev = instr[2:0];

  assign pc_dbg = pc;
  assign instr_dbg = instr;
  assign jmp_dbg = 8'h00;
  assign r0_dbg = gpr[0];
  assign r1_dbg = gpr[1];
  assign r2_dbg = gpr[2];
  assign r3_dbg = gpr[3];

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      pc <= 8'h00;
      led <= 8'h00;
      seg8 <= 8'h00;
      for (int i = 0; i < 4; i++) begin
        gpr[i] <= 8'h00;
      end
    end else if (en) begin
      pc <= pc + 8'h01;

      unique case (op)
        2'b00: begin
          gpr[rd] <= gpr[rs1] + gpr[rs2];
        end
        2'b10: begin
          gpr[rd] <= {6'h00, imm2} << {shift2, 1'b0};
        end
        2'b11: begin
          if (gpr[0] != gpr[rs2]) begin
            pc <= pc + branch_delta;
          end
        end
        2'b01: begin
          if (io_rw) begin
            unique case (io_dev)
              3'b000: led <= gpr[rd];
              3'b001: seg8 <= gpr[rd];
              default: begin
              end
            endcase
          end else begin
            unique case (io_dev)
              3'b000: gpr[rd] <= sw;
              3'b001: gpr[rd] <= {3'b000, button};
              default: gpr[rd] <= 8'h00;
            endcase
          end
        end
        default: begin
        end
      endcase
    end
  end
endmodule
/* verilator lint_on DECLFILENAME */
