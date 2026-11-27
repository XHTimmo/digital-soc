module MPSoCDigital #(
  parameter UART_CPB = 104,
  parameter [7:0] DEFAULT_SEL = 8'h00,
  parameter I2C_TICK = 10,
  parameter integer CMD_TIMEOUT_CYCLES = 1200000,
  parameter integer TILE_COUNT = 3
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
  input [15:0] customIn,

  output [TILE_COUNT-1:0] tile_reset, tile_core_en,
  output [TILE_COUNT-1:0][7:0] tile_btn, tile_dip,
  output [TILE_COUNT-1:0][15:0] tile_custom_in,
  output [TILE_COUNT-1:0][7:0] tile_ram_rdata,
  input  [TILE_COUNT-1:0][7:0] tile_ram_addr, tile_ram_wdata, tile_led,
  input  [TILE_COUNT-1:0] tile_ram_wen, tile_led_update, tile_hex_update,
  input  [TILE_COUNT-1:0][3:0] tile_hex0, tile_hex1,
  input  [TILE_COUNT-1:0][15:0] tile_custom_out
);
  wire [7:0] ram_rdata, ram_addr, ram_wdata;
  wire ram_wen;
  wire [7:0] selected_led;
  wire selected_ledUpdate;
  wire [3:0] selected_hex0, selected_hex1;
  wire selected_hexUpdate;
  wire [15:0] selected_customOut;
  wire [6:0] ctrl_sel, boot_tile;
  wire ctrl_sel_valid, boot_override;
  wire eeprom_busy; // EEPROM busy is informational; store_ack accepts requests.
  wire [7:0] rx_data, tx_data, ctrl_ram_waddr, ctrl_ram_wdata, ctrl_ram_raddr, ctrl_ram_rdata;
  wire rx_valid, tx_valid, tx_busy, ctrl_ram_wen, store_req, store_ack;
  wire core_en, ctrl_tile_rst, load_active;
  wire func_i2c_scl_oe_n, func_i2c_sda_oe_n;
  wire [6:0] tileSel = ctrl_sel_valid ? ctrl_sel : tileSel_ext;
  wire host_req, host_write, host_done, host_error;
  wire [8:0] host_addr;
  wire [7:0] host_rdata, host_wdata;
  wire boot_busy, image_wen, image_failed;
  wire [7:0] image_addr, image_data;
  reg init_active, recovery_hold;
  wire ram_boot_busy = init_active || boot_busy;
  wire uart_ram_write = ctrl_ram_wen && load_active;
  wire tile_rst = reset | reset_tile | ctrl_tile_rst | ram_boot_busy | recovery_hold | load_active;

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

  // Clear all locations at system reset and after an unsuccessful image read.
  reg [7:0] init_addr;
  always @(posedge clock or posedge reset) begin
    if (reset) begin
      init_addr   <= 8'h00;
      init_active <= 1'b1;
    end else if (image_failed) begin
      init_addr <= 8'h00;
      init_active <= 1'b1;
    end else if (init_active) begin
      init_active <= (init_addr != 8'hff);
      init_addr   <= init_addr + 8'h01;
    end
  end

  // A failed boot stays stopped through the scrub and until a UART W actually
  // writes a byte. The parser then keeps load_active asserted until T.
  always @(posedge clock or posedge reset) begin
    if (reset) recovery_hold <= 1'b0;
    else if (image_failed) recovery_hold <= 1'b1;
    else if (uart_ram_write) recovery_hold <= 1'b0;
  end

  wire [7:0] ram_addr_mux  = init_active ? init_addr
                             : image_wen ? image_addr
                             : uart_ram_write ? ctrl_ram_waddr : ram_addr;
  wire       ram_wen_mux   = init_active | image_wen | uart_ram_write | ram_wen;
  wire [7:0] ram_wdata_mux = init_active ? 8'h00
                             : image_wen ? image_data
                             : uart_ram_write ? ctrl_ram_wdata : ram_wdata;
  reg [7:0] led_reg;
  reg [3:0] hex_reg0, hex_reg1;

  localparam SEL_WIDTH = TILE_COUNT > 1 ? $clog2(TILE_COUNT) : 1;
  wire selected = {1'b0, tileSel} < 8'(TILE_COUNT);
  wire [SEL_WIDTH-1:0] slot = SEL_WIDTH'(tileSel);

  assign selected_led = selected ? tile_led[slot] : 8'h00;
  assign selected_ledUpdate = selected && tile_led_update[slot];
  assign selected_hex0 = selected ? tile_hex0[slot] : 4'h0;
  assign selected_hex1 = selected ? tile_hex1[slot] : 4'h0;
  assign selected_hexUpdate = selected && tile_hex_update[slot];
  assign selected_customOut = selected ? tile_custom_out[slot] : 16'h0000;
  assign ram_addr = selected ? tile_ram_addr[slot] : 8'h00;
  assign ram_wen = selected && !tile_rst && tile_ram_wen[slot];
  assign ram_wdata = selected ? tile_ram_wdata[slot] : 8'h00;

  for (genvar i = 0; i < TILE_COUNT; i++) begin : slots
    wire active_slot = tileSel == 7'(i);
    assign tile_reset[i] = tile_rst || !active_slot;
    assign tile_core_en[i] = core_en || tile_reset[i];
    assign tile_btn[i] = active_slot ? gpio_sync[31:24] : 8'h00;
    assign tile_dip[i] = active_slot ? gpio_sync[23:16] : 8'h00;
    assign tile_custom_in[i] = active_slot ? gpio_sync[15:0] : 16'h0000;
    assign tile_ram_rdata[i] = active_slot ? ram_rdata : 8'h00;
  end

  always @(posedge clock or posedge reset) begin
    if (reset) begin
      led_reg <= 8'h00;
      hex_reg0 <= 4'h0;
      hex_reg1 <= 4'h0;
    end else if (!selected) begin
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
    .ram_boot_busy(ram_boot_busy), .ram_rdata(ctrl_ram_rdata), .tx_busy(tx_busy), .boot_tile(boot_tile),
    .boot_override(boot_override), .store_ack(store_ack),
    .host_req(host_req), .host_write(host_write), .host_addr(host_addr),
    .host_wdata(host_wdata), .host_done(host_done), .host_error(host_error), .host_rdata(host_rdata),
    .store_req(store_req), .ctrl_sel(ctrl_sel), .ctrl_sel_valid(ctrl_sel_valid),
    .ram_wen(ctrl_ram_wen), .ram_waddr(ctrl_ram_waddr), .ram_wdata(ctrl_ram_wdata),
    .ram_raddr(ctrl_ram_raddr), .tx_data(tx_data), .tx_valid(tx_valid),
    .core_en(core_en), .tile_rst_req(ctrl_tile_rst), .load_active(load_active)
  );
  i2c_eeprom #(.TICK_DIV(I2C_TICK)) i2c_eeprom_i (
    .clk(clock), .rst_n(~reset), .scl_oe_n(func_i2c_scl_oe_n),
    .sda_oe_n(func_i2c_sda_oe_n), .sda_i(i2c_sda_in),
    .boot_override(boot_override), .boot_tile(boot_tile),
    .boot_busy(boot_busy), .image_wen(image_wen), .image_addr(image_addr),
    .image_data(image_data), .image_failed(image_failed),
    .host_req(host_req), .host_write(host_write), .host_addr(host_addr),
    .host_wdata(host_wdata), .host_done(host_done), .host_error(host_error), .host_rdata(host_rdata),
    .store_req(store_req), .store_tile(ctrl_sel), .busy(eeprom_busy), .store_ack(store_ack)
  );

  reg [7:0] memory [0:255];
  always @(posedge clock) begin
    if (!reset && ram_wen_mux)
      memory[ram_addr_mux] <= ram_wdata_mux;
  end
  assign ram_rdata = memory[ram_addr_mux];
  assign ctrl_ram_rdata = memory[ctrl_ram_raddr];

  assign led = reset ? 8'h00 : led_reg;
  assign hex7seg_0 = reset ? 4'h0 : hex_reg0;
  assign hex7seg_1 = reset ? 4'h0 : hex_reg1;
  assign customOut = reset ? 16'h0000 : selected_customOut;
  assign i2c_scl_oe_n = reset | func_i2c_scl_oe_n;
  assign i2c_sda_oe_n = reset | func_i2c_sda_oe_n;
endmodule
