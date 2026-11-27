module SCPUFrameDesign #(
  parameter int IO_WIDTH = 66,
  parameter int UART_CPB = 104,
  parameter int I2C_TICK = 10,
  parameter int CMD_TIMEOUT_CYCLES = 1200000
) (
  input  logic                clock,
  input  logic                reset,
  input  logic [IO_WIDTH-1:0] io_in,
  output logic [IO_WIDTH-1:0] io_out,
  output logic [IO_WIDTH-1:0] io_oe
);

  localparam int CUSTOM_WIDTH = 15;
  wire uart_rxd = io_in[0];
  wire i2c_sda_in = io_in[3];
  wire uart_txd;
  wire i2c_scl_oe_n;
  wire i2c_sda_oe_n;
  wire [7:0] led;
  wire [3:0] hex7seg_0, hex7seg_1;
  wire [15:0] custom_out;
  // io_in[50] is the low fallback bit; io_in[49] adds the high bit.
  // The combined value 00/01/10 selects Tile0/1/2. Both bits
  // are synchronized and captured together on the third clock after reset
  // release. The RAM clear sweep keeps all tiles reset for 256 cycles.
  // EEPROM and UART selections can override this held fallback.
  logic [1:0] tile_sel_sample_cnt;
  logic [1:0] tile_sel_fb;
  (* ASYNC_REG = "TRUE" *) logic [1:0] tile_sel_meta, tile_sel_sync;
  always_ff @(posedge clock or posedge reset) begin
    if (reset) begin
      tile_sel_sample_cnt <= 2'd0;
      tile_sel_fb         <= 2'b00;
      tile_sel_meta       <= 2'b00;
      tile_sel_sync       <= 2'b00;
    end else begin
      tile_sel_meta <= {io_in[49], io_in[50]};
      tile_sel_sync <= tile_sel_meta;
      if (tile_sel_sample_cnt != 2'd3) begin
        tile_sel_sample_cnt <= tile_sel_sample_cnt + 2'd1;
        if (tile_sel_sample_cnt == 2'd2) tile_sel_fb <= tile_sel_sync;
      end
    end
  end
  wire [15:0] custom_in = {3'b000, io_in[48:36]};

  MPSoCDigital #(
    .UART_CPB(UART_CPB),
    .I2C_TICK(I2C_TICK),
    .CMD_TIMEOUT_CYCLES(CMD_TIMEOUT_CYCLES),
    .DEFAULT_SEL(8'h00)
  ) u_soc (
    .clock(clock),
    .reset(reset),
    .reset_tile(1'b0),
    .tileSel_ext({5'b00000, tile_sel_fb}),
    .uart_rxd(uart_rxd),
    .uart_txd(uart_txd),
    .i2c_scl_oe_n(i2c_scl_oe_n),
    .i2c_sda_oe_n(i2c_sda_oe_n),
    .i2c_sda_in(i2c_sda_in),
    .led(led),
    .btn(io_in[11:4]),
    .dip(io_in[19:12]),
    .hex7seg_0(hex7seg_0),
    .hex7seg_1(hex7seg_1),
    .customOut(custom_out),
    .customIn(custom_in)
  );

  always_comb begin
    io_out = '0;
    io_oe = '0;
    io_out[1] = uart_txd;
    io_oe[1] = 1'b1;
    io_out[2] = 1'b0;
    io_oe[2] = ~i2c_scl_oe_n;
    io_out[3] = 1'b0;
    io_oe[3] = ~i2c_sda_oe_n;
    io_out[27:20] = led;
    io_oe[27:20] = 8'hff;
    io_out[31:28] = hex7seg_0;
    io_oe[31:28] = 4'hf;
    io_out[35:32] = hex7seg_1;
    io_oe[35:32] = 4'hf;
    io_out[65:51] = custom_out[CUSTOM_WIDTH-1:0];
    io_oe[65:51] = 15'h7fff;
  end

endmodule
