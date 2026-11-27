module MuxKeyInternal #(NR_KEY = 2, KEY_LEN = 1, DATA_LEN = 1, HAS_DEFAULT = 0) (
  output reg [DATA_LEN-1:0] out,
  input [KEY_LEN-1:0] key,
  input [DATA_LEN-1:0] default_out,
  input [NR_KEY*(KEY_LEN + DATA_LEN)-1:0] lut
);

  localparam PAIR_LEN = KEY_LEN + DATA_LEN;
  wire [PAIR_LEN-1:0] pair_list [NR_KEY-1:0];
  wire [KEY_LEN-1:0] key_list [NR_KEY-1:0];
  wire [DATA_LEN-1:0] data_list [NR_KEY-1:0];

  genvar n;
  generate
    for (n = 0; n < NR_KEY; n = n + 1) begin
      assign pair_list[n] = lut[PAIR_LEN*(n+1)-1 : PAIR_LEN*n];
      assign data_list[n] = pair_list[n][DATA_LEN-1:0];
      assign key_list[n]  = pair_list[n][PAIR_LEN-1:DATA_LEN];
    end
  endgenerate

  reg [DATA_LEN-1 : 0] lut_out;
  reg hit;
  integer i;
  always @(*) begin
    lut_out = 0;
    hit = 0;
    for (i = 0; i < NR_KEY; i = i + 1) begin
      lut_out = lut_out | ({DATA_LEN{key == key_list[i]}} & data_list[i]);
      hit = hit | (key == key_list[i]);
    end
    if (!HAS_DEFAULT) out = lut_out;
    else out = (hit ? lut_out : default_out);
  end
endmodule

module MuxKeyWithDefault #(NR_KEY = 2, KEY_LEN = 1, DATA_LEN = 1) (
  output [DATA_LEN-1:0] out,
  input [KEY_LEN-1:0] key,
  input [DATA_LEN-1:0] default_out,
  input [NR_KEY*(KEY_LEN + DATA_LEN)-1:0] lut
);
  MuxKeyInternal #(NR_KEY, KEY_LEN, DATA_LEN, 1) i0 (out, key, default_out, lut);
endmodule

module Register #(DATA_WIDTH = 1, DEFAULT = 1'b0)(
	input clk,
	input rst,
	input wen,
	input [DATA_WIDTH-1:0] din,
	output reg [DATA_WIDTH-1:0] dout
);
	always @(posedge clk) begin
		if (rst) dout <= DEFAULT;
		else if (wen) dout <= din;
	end
endmodule

module RegisterFile #(ADDR_WIDTH = 1, DATA_WIDTH = 1) (
	input clk,
	input rst,
	input [ADDR_WIDTH-1:0] raddr1,
	input [ADDR_WIDTH-1:0] raddr2,
	output [DATA_WIDTH-1:0] rdata1,
	output [DATA_WIDTH-1:0] rdata2,
	input [ADDR_WIDTH-1:0] waddr,
	input [DATA_WIDTH-1:0] wdata,
	input [ADDR_WIDTH-1:0] rdaddr,
	output [DATA_WIDTH-1:0] rddata,
	output [DATA_WIDTH-1:0] r0,
	input wen
);
	reg [DATA_WIDTH-1:0] regs [2**ADDR_WIDTH-1:0];
	always @(posedge clk) begin
		if (rst) begin
			integer i;
			for (i = 0; i < 2**ADDR_WIDTH; i = i + 1) begin
				regs[i] <= {DATA_WIDTH{1'b0}};
			end
		end
		else if (wen)
			regs[waddr] <= wdata;
	end
	assign rdata1 = regs[raddr1];
	assign rdata2 = regs[raddr2];
	assign rddata = regs[rdaddr];
	assign r0 = regs[0];
endmodule

module PC (
	input clk,
	input rst,
	input wen,
	input is_benr0,
	input [7:0] jump_addr,
	output [7:0] pc_out
);
  wire [7:0] pc_in;
  Register #(.DATA_WIDTH(8), .DEFAULT(8'b0)) pc_reg (
	.clk(clk),
	.rst(rst),
	.wen(wen),
	.din(pc_in),
	.dout(pc_out)
  );
  assign pc_in = is_benr0 ? jump_addr : pc_out + 8'd1;
endmodule

module EXU (
	input [1:0] opcode,
	input [7:0] rs1_data,
	input [7:0] rs2_data,
	input [1:0] imm,
	input [1:0] s,
	input [7:0] dev_rdata,
	output [7:0] rd_wdata
);
	MuxKeyWithDefault #(
		.NR_KEY(3),
		.KEY_LEN(2),
		.DATA_LEN(8)
	) mux0 (
		.out(rd_wdata),
		.key(opcode),
		.default_out(8'b0),
		.lut({
			2'b00, rs1_data + rs2_data,
			2'b01, dev_rdata,
			2'b10, {6'b0, imm} << ({1'b0, s} << 1)
		})
	);
endmodule

module ScpuCore (
    input  wire        clock,
    input  wire        reset,
    input  wire        en,
    output wire [7:0]  imem_addr,
    input  wire [7:0]  imem_rdata,
    output wire        dev_req,
    output wire        dev_we,
    output wire [2:0]  dev_idx,
    output wire [7:0]  dev_wdata,
    input  wire [7:0]  dev_rdata
  );
  wire [1:0] opcode = imem_rdata[7:6];
  wire [1:0] rd = imem_rdata[5:4];
  wire [1:0] rs1 = imem_rdata[3:2];
  wire [1:0] rs2 = imem_rdata[1:0];

  wire io = imem_rdata[3];
  wire [1:0] imm = imem_rdata[1:0];
  wire [3:0] offset = imem_rdata[5:2];
  wire [7:0] rs1_data, rs2_data, rd_wdata, pc_out, jump_addr, r0;
  wire is_benr0;
  wire [1:0] s = imem_rdata[3:2];

  assign imem_addr = pc_out;
  assign dev_req = (opcode == 2'b01);
  assign dev_we = (opcode == 2'b01) && (io == 1'b1);
  assign is_benr0 = (opcode == 2'b11) && (rs2_data != r0);
  assign jump_addr = pc_out + {{4{offset[3]}}, offset};
  assign dev_idx = imem_rdata[2:0];

  PC mypc(
    .clk(clock),
    .rst(reset),
    .is_benr0(is_benr0),
    .jump_addr(jump_addr),
    .pc_out(pc_out),
    .wen(en)
  );
  EXU myexu(
    .opcode(opcode),
    .rs1_data(rs1_data),
    .rs2_data(rs2_data),
    .imm(imm),
    .s(s),
    .rd_wdata(rd_wdata),
    .dev_rdata(dev_rdata)
  );
  RegisterFile #(.ADDR_WIDTH(2), .DATA_WIDTH(8)) myregfile(
    .clk(clock),
    .rst(reset),
    .raddr1(rs1),
    .raddr2(rs2),
    .rdata1(rs1_data),
    .rdata2(rs2_data),
    .waddr(rd),
    .wdata(rd_wdata),
    .rdaddr(rd),
    .rddata(dev_wdata),
    .r0(r0),
    .wen(en && ((opcode == 2'b00) || (opcode == 2'b10) || (opcode == 2'b01 && io == 1'b0)))
  );
endmodule
