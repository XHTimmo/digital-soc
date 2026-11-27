// tileSel values 0, 1, and 2 select the three independent tiles.
module TileMultiplexer (
  input  [6:0] io_sel,
  output reg [7:0] io_out_led,
  output reg io_out_ledUpdate,
  input [7:0] io_out_btn, io_out_dip,
  output reg [3:0] io_out_hex7seg_0, io_out_hex7seg_1,
  output reg io_out_hex7segUpdate,
  output reg [15:0] io_out_customOut,
  input [15:0] io_out_customIn,
  output reg [7:0] io_out_ramAddr,
  output reg io_out_ramWen,
  output reg [7:0] io_out_ramWdata,
  input [7:0] io_out_ramRdata,
  input [7:0] tile0_led,
  input tile0_ledUpdate,
  output [7:0] tile0_btn, tile0_dip,
  input [3:0] tile0_hex0, tile0_hex1,
  input tile0_hexUpdate,
  input [15:0] tile0_customOut,
  output [15:0] tile0_customIn,
  input [7:0] tile0_ramAddr,
  input tile0_ramWen,
  input [7:0] tile0_ramWdata,
  output [7:0] tile0_ramRdata,
  input [7:0] tile1_led,
  input tile1_ledUpdate,
  output [7:0] tile1_btn, tile1_dip,
  input [3:0] tile1_hex0, tile1_hex1,
  input tile1_hexUpdate,
  input [15:0] tile1_customOut,
  output [15:0] tile1_customIn,
  input [7:0] tile1_ramAddr,
  input tile1_ramWen,
  input [7:0] tile1_ramWdata,
  output [7:0] tile1_ramRdata,
  input [7:0] tile2_led,
  input tile2_ledUpdate,
  output [7:0] tile2_btn, tile2_dip,
  input [3:0] tile2_hex0, tile2_hex1,
  input tile2_hexUpdate,
  input [15:0] tile2_customOut,
  output [15:0] tile2_customIn,
  input [7:0] tile2_ramAddr,
  input tile2_ramWen,
  input [7:0] tile2_ramWdata,
  output [7:0] tile2_ramRdata
);
  wire sel0 = io_sel == 7'd0;
  wire sel1 = io_sel == 7'd1;
  wire sel2 = io_sel == 7'd2;
  assign tile0_btn = sel0 ? io_out_btn : 8'h00;
  assign tile0_dip = sel0 ? io_out_dip : 8'h00;
  assign tile0_customIn = sel0 ? io_out_customIn : 16'h0000;
  assign tile0_ramRdata = sel0 ? io_out_ramRdata : 8'h00;
  assign tile1_btn = sel1 ? io_out_btn : 8'h00;
  assign tile1_dip = sel1 ? io_out_dip : 8'h00;
  assign tile1_customIn = sel1 ? io_out_customIn : 16'h0000;
  assign tile1_ramRdata = sel1 ? io_out_ramRdata : 8'h00;
  assign tile2_btn = sel2 ? io_out_btn : 8'h00;
  assign tile2_dip = sel2 ? io_out_dip : 8'h00;
  assign tile2_customIn = sel2 ? io_out_customIn : 16'h0000;
  assign tile2_ramRdata = sel2 ? io_out_ramRdata : 8'h00;
  always @(*) begin
    io_out_led = 8'h00;
    io_out_ledUpdate = 1'b0;
    io_out_hex7seg_0 = 4'h0;
    io_out_hex7seg_1 = 4'h0;
    io_out_hex7segUpdate = 1'b0;
    io_out_customOut = 16'h0000;
    io_out_ramAddr = 8'h00;
    io_out_ramWen = 1'b0;
    io_out_ramWdata = 8'h00;
    case (io_sel)
      7'd0: begin
        io_out_led = tile0_led;
        io_out_ledUpdate = tile0_ledUpdate;
        io_out_hex7seg_0 = tile0_hex0;
        io_out_hex7seg_1 = tile0_hex1;
        io_out_hex7segUpdate = tile0_hexUpdate;
        io_out_customOut = tile0_customOut;
        io_out_ramAddr = tile0_ramAddr;
        io_out_ramWen = tile0_ramWen;
        io_out_ramWdata = tile0_ramWdata;
      end
      7'd1: begin
        io_out_led = tile1_led;
        io_out_ledUpdate = tile1_ledUpdate;
        io_out_hex7seg_0 = tile1_hex0;
        io_out_hex7seg_1 = tile1_hex1;
        io_out_hex7segUpdate = tile1_hexUpdate;
        io_out_customOut = tile1_customOut;
        io_out_ramAddr = tile1_ramAddr;
        io_out_ramWen = tile1_ramWen;
        io_out_ramWdata = tile1_ramWdata;
      end
      7'd2: begin
        io_out_led = tile2_led;
        io_out_ledUpdate = tile2_ledUpdate;
        io_out_hex7seg_0 = tile2_hex0;
        io_out_hex7seg_1 = tile2_hex1;
        io_out_hex7segUpdate = tile2_hexUpdate;
        io_out_customOut = tile2_customOut;
        io_out_ramAddr = tile2_ramAddr;
        io_out_ramWen = tile2_ramWen;
        io_out_ramWdata = tile2_ramWdata;
      end
      default: begin end
    endcase
  end
endmodule

module ram_256x8 (
  input [7:0] R0_addr,
  input R0_en, R0_clk,
  output [7:0] R0_data,
  input [7:0] W0_addr,
  input W0_en, W0_clk,
  input [7:0] W0_data,
  input [7:0] R1_addr,
  output [7:0] R1_data
);
  reg [7:0] Memory [0:255];
  always @(posedge W0_clk)
    if (W0_en) Memory[W0_addr] <= W0_data;
  assign R0_data = R0_en ? Memory[R0_addr] : 8'bx;
  assign R1_data = Memory[R1_addr];
endmodule

module MPSoCDigital #(
  parameter UART_CPB = 104,
  parameter [7:0] DEFAULT_SEL = 8'h00,
  parameter I2C_TICK = 10,
  parameter integer CMD_TIMEOUT_CYCLES = 1200000
) (
  input clock, reset, reset_tile,
  input [6:0] tileSel_ext,
  input uart_rxd,
  output uart_txd,
  output i2c_scl_oe_n, i2c_sda_oe_n,
  input i2c_sda_in,
  output [7:0] led,
  input [7:0] btn, dip,
  output [3:0] hex7seg_0, hex7seg_1,
  output [15:0] customOut,
  input [15:0] customIn
);
  wire [7:0] ram_rdata, ram_addr, ram_wdata;
  wire ram_wen;
  wire [7:0] selected_led;
  wire selected_ledUpdate;
  wire [3:0] selected_hex0, selected_hex1;
  wire selected_hexUpdate;
  wire [15:0] selected_customOut;
  wire [6:0] ctrl_sel, boot_tile;
  wire ctrl_sel_valid, boot_override, eeprom_busy;
  wire [7:0] rx_data, tx_data, ctrl_ram_waddr, ctrl_ram_wdata, ctrl_ram_raddr, ctrl_ram_rdata;
  wire rx_valid, tx_valid, tx_busy, ctrl_ram_wen, store_req, store_ack;
  wire core_en, ctrl_tile_rst, load_active;
  wire func_i2c_scl_oe_n, func_i2c_sda_oe_n;
  wire [6:0] tileSel = ctrl_sel_valid ? ctrl_sel : tileSel_ext;
  wire tile_rst = reset | reset_tile | ctrl_tile_rst | init_active | load_active;

  // Independent asynchronous GPIO levels. These flops run at the control
  // clock rate, not the slow core pace. Multi-bit words need an external
  // stable window/handshake; this is not an atomic bus synchronizer/debouncer.
  (* ASYNC_REG = "TRUE" *) reg [31:0] gpio_meta, gpio_sync;
  always @(posedge clock or posedge reset) begin
    if (reset) begin
      gpio_meta <= 32'b0;
      gpio_sync <= 32'b0;
    end else begin
      gpio_meta <= {btn, dip, customIn};
      gpio_sync <= gpio_meta;
    end
  end

  // Power-on RAM clear: sweep all 256 addresses with zero writes right after
  // reset so the cores never fetch random memory contents on silicon. Tiles
  // stay in reset during the sweep (~21 us at 12 MHz) and the sweep wins the
  // RAM write port over the UART control path; UART reads via R1 and the rest
  // of the control plane are unaffected. In the frame configuration reset is
  // only asserted at power-on, so this runs once per power-up.
  reg [7:0] init_addr;
  reg       init_active;
  always @(posedge clock or posedge reset) begin
    if (reset) begin
      init_addr   <= 8'h00;
      init_active <= 1'b1;
    end else if (init_active) begin
      init_active <= (init_addr != 8'hff);
      init_addr   <= init_addr + 8'h01;
    end
  end

  wire uart_ram_write = ctrl_ram_wen & load_active;
  wire [7:0] ram_addr_mux  = init_active ? init_addr
                             : uart_ram_write ? ctrl_ram_waddr : ram_addr;
  wire       ram_wen_mux   = init_active | uart_ram_write | ram_wen;
  wire [7:0] ram_wdata_mux = init_active ? 8'h00
                             : uart_ram_write ? ctrl_ram_wdata : ram_wdata;
  reg [7:0] led_reg;
  reg [3:0] hex_reg0, hex_reg1;

  wire [7:0] tile0_led, tile1_led, tile2_led;
  wire tile0_ledUpdate, tile1_ledUpdate, tile2_ledUpdate;
  wire [3:0] tile0_hex0, tile0_hex1, tile1_hex0, tile1_hex1, tile2_hex0, tile2_hex1;
  wire tile0_hexUpdate, tile1_hexUpdate, tile2_hexUpdate;
  wire [15:0] tile0_customOut, tile1_customOut, tile2_customOut;
  wire [7:0] tile0_ramAddr, tile1_ramAddr, tile2_ramAddr;
  wire [7:0] tile0_ramWdata, tile1_ramWdata, tile2_ramWdata;
  wire tile0_ramWen, tile1_ramWen, tile2_ramWen;
  wire [7:0] tile0_btn, tile0_dip, tile1_btn, tile1_dip, tile2_btn, tile2_dip;
  wire [15:0] tile0_customIn, tile1_customIn, tile2_customIn;
  wire [7:0] tile0_ramRdata, tile1_ramRdata, tile2_ramRdata;

  always @(posedge clock or posedge reset) begin
    if (reset) begin
      led_reg <= 8'h00;
      hex_reg0 <= 4'h0;
      hex_reg1 <= 4'h0;
    end else if (tileSel > 7'd2) begin
      led_reg <= 8'h00;
      hex_reg0 <= 4'h0;
      hex_reg1 <= 4'h0;
    end else begin
      if (selected_ledUpdate) led_reg <= selected_led;
      if (selected_hexUpdate) begin
        hex_reg0 <= selected_hex0;
        hex_reg1 <= selected_hex1;
      end
    end
  end

  uart_rx #(.CLKS_PER_BIT(UART_CPB)) uart_rx_i (
    .clk(clock), .rst_n(~reset), .rxd(uart_rxd),
    .rx_data(rx_data), .rx_valid(rx_valid)
  );
  uart_tx #(.CLKS_PER_BIT(UART_CPB)) uart_tx_i (
    .clk(clock), .rst_n(~reset), .tx_data(tx_data),
    .tx_valid(tx_valid), .txd(uart_txd), .tx_busy(tx_busy)
  );
  soc_ctrl #(.DEFAULT_SEL(DEFAULT_SEL), .CMD_TIMEOUT_CYCLES(CMD_TIMEOUT_CYCLES)) soc_ctrl_i (
    .clk(clock), .rst_n(~reset), .rx_data(rx_data), .rx_valid(rx_valid),
    .ram_rdata(ctrl_ram_rdata), .tx_busy(tx_busy), .boot_tile(boot_tile),
    .boot_override(boot_override), .store_ack(store_ack),
    .store_req(store_req), .ctrl_sel(ctrl_sel), .ctrl_sel_valid(ctrl_sel_valid),
    .ram_wen(ctrl_ram_wen), .ram_waddr(ctrl_ram_waddr), .ram_wdata(ctrl_ram_wdata),
    .ram_raddr(ctrl_ram_raddr), .tx_data(tx_data), .tx_valid(tx_valid),
    .core_en(core_en), .tile_rst_req(ctrl_tile_rst), .load_active(load_active)
  );
  i2c_eeprom #(.TICK_DIV(I2C_TICK)) i2c_eeprom_i (
    .clk(clock), .rst_n(~reset), .scl_oe_n(func_i2c_scl_oe_n),
    .sda_oe_n(func_i2c_sda_oe_n), .sda_i(i2c_sda_in),
    .boot_override(boot_override), .boot_tile(boot_tile),
    .store_req(store_req), .store_tile(ctrl_sel), .busy(eeprom_busy), .store_ack(store_ack)
  );

  TileMultiplexer mux (
    .io_sel(tileSel),
    .io_out_led(selected_led), .io_out_ledUpdate(selected_ledUpdate),
    .io_out_btn(gpio_sync[31:24]), .io_out_dip(gpio_sync[23:16]),
    .io_out_hex7seg_0(selected_hex0), .io_out_hex7seg_1(selected_hex1),
    .io_out_hex7segUpdate(selected_hexUpdate),
    .io_out_customOut(selected_customOut), .io_out_customIn(gpio_sync[15:0]),
    .io_out_ramAddr(ram_addr), .io_out_ramWen(ram_wen),
    .io_out_ramWdata(ram_wdata), .io_out_ramRdata(ram_rdata),
    .tile0_led(tile0_led), .tile0_ledUpdate(tile0_ledUpdate),
    .tile0_btn(tile0_btn), .tile0_dip(tile0_dip),
    .tile0_hex0(tile0_hex0), .tile0_hex1(tile0_hex1),
    .tile0_hexUpdate(tile0_hexUpdate), .tile0_customOut(tile0_customOut),
    .tile0_customIn(tile0_customIn), .tile0_ramAddr(tile0_ramAddr),
    .tile0_ramWen(tile0_ramWen), .tile0_ramWdata(tile0_ramWdata),
    .tile0_ramRdata(tile0_ramRdata),
    .tile1_led(tile1_led), .tile1_ledUpdate(tile1_ledUpdate),
    .tile1_btn(tile1_btn), .tile1_dip(tile1_dip),
    .tile1_hex0(tile1_hex0), .tile1_hex1(tile1_hex1),
    .tile1_hexUpdate(tile1_hexUpdate), .tile1_customOut(tile1_customOut),
    .tile1_customIn(tile1_customIn), .tile1_ramAddr(tile1_ramAddr),
    .tile1_ramWen(tile1_ramWen), .tile1_ramWdata(tile1_ramWdata),
    .tile1_ramRdata(tile1_ramRdata),
    .tile2_led(tile2_led), .tile2_ledUpdate(tile2_ledUpdate),
    .tile2_btn(tile2_btn), .tile2_dip(tile2_dip),
    .tile2_hex0(tile2_hex0), .tile2_hex1(tile2_hex1),
    .tile2_hexUpdate(tile2_hexUpdate), .tile2_customOut(tile2_customOut),
    .tile2_customIn(tile2_customIn), .tile2_ramAddr(tile2_ramAddr),
    .tile2_ramWen(tile2_ramWen), .tile2_ramWdata(tile2_ramWdata),
    .tile2_ramRdata(tile2_ramRdata)
  );

  // Clock the tiles while they are held in reset. The tile registers use
  // synchronous resets with priority over core_en, but after clock-gating
  // insertion their clock only toggles on core_en pulses; at the slow demo
  // pace the first pulse comes long after reset release, leaving the tiles
  // in an undefined state on silicon. OR-ing the per-tile reset into the
  // enable makes every sync reset clear within a few clocks.
  wire tile0_rst = (tileSel != 7'h00) | tile_rst;
  wire tile1_rst = (tileSel != 7'h01) | tile_rst;
  wire tile2_rst = (tileSel != 7'h02) | tile_rst;

  Tile0 tile0 (
    .clock(clock), .reset(tile0_rst), .core_en(core_en | tile0_rst),
    .io_led(tile0_led), .io_ledUpdate(tile0_ledUpdate),
    .io_btn(tile0_btn), .io_dip(tile0_dip),
    .io_hex7seg_0(tile0_hex0), .io_hex7seg_1(tile0_hex1),
    .io_hex7segUpdate(tile0_hexUpdate), .io_customOut(tile0_customOut),
    .io_customIn(tile0_customIn), .io_ramAddr(tile0_ramAddr),
    .io_ramWen(tile0_ramWen), .io_ramWdata(tile0_ramWdata),
    .io_ramRdata(tile0_ramRdata)
  );
  Tile1 tile1 (
    .clock(clock), .reset(tile1_rst), .core_en(core_en | tile1_rst),
    .io_led(tile1_led), .io_ledUpdate(tile1_ledUpdate),
    .io_btn(tile1_btn), .io_dip(tile1_dip),
    .io_hex7seg_0(tile1_hex0), .io_hex7seg_1(tile1_hex1),
    .io_hex7segUpdate(tile1_hexUpdate), .io_customOut(tile1_customOut),
    .io_customIn(tile1_customIn), .io_ramAddr(tile1_ramAddr),
    .io_ramWen(tile1_ramWen), .io_ramWdata(tile1_ramWdata),
    .io_ramRdata(tile1_ramRdata)
  );
  XingHuoNpuTile tile2 (
    .clock(clock), .reset(tile2_rst),
    .io_led(tile2_led), .io_ledUpdate(tile2_ledUpdate),
    .io_btn(tile2_btn), .io_dip(tile2_dip),
    .io_hex7seg_0(tile2_hex0), .io_hex7seg_1(tile2_hex1),
    .io_hex7segUpdate(tile2_hexUpdate), .io_customOut(tile2_customOut),
    .io_customIn(tile2_customIn), .io_ramAddr(tile2_ramAddr),
    .io_ramWen(tile2_ramWen), .io_ramWdata(tile2_ramWdata),
    .io_ramRdata(tile2_ramRdata)
  );

  ram_256x8 ram_ext (
    .R0_addr(ram_addr_mux), .R0_en(1'b1), .R0_clk(clock),
    .R0_data(ram_rdata), .W0_addr(ram_addr_mux), .W0_en(ram_wen_mux),
    .W0_clk(clock), .W0_data(ram_wdata_mux),
    .R1_addr(ctrl_ram_raddr), .R1_data(ctrl_ram_rdata)
  );
  assign led = reset ? 8'h00 : led_reg;
  assign hex7seg_0 = reset ? 4'h0 : hex_reg0;
  assign hex7seg_1 = reset ? 4'h0 : hex_reg1;
  assign customOut = reset ? 16'h0000 : selected_customOut;
  assign i2c_scl_oe_n = reset | func_i2c_scl_oe_n;
  assign i2c_sda_oe_n = reset | func_i2c_sda_oe_n;
endmodule
