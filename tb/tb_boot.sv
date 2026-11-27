`timescale 1ns/1ps
module tb_boot #(parameter CPB = 8, I2C_TICK = 3);
  bit clock, reset, reset_tile;
  always #5 clock = ~clock;
  reg uart_rxd = 1;
  wire uart_txd, scl, sda_release, slave_low;
  wire sda = sda_release && !slave_low;
  wire [1:0] tile_reset;
  reg [7:0] addr;
  wire [1:0][7:0] tile_data;
  MPSoCDigital #(.CMD_TIMEOUT_CYCLES(2500), .TILE_COUNT(2), .UART_CPB(CPB), .I2C_TICK(I2C_TICK)) dut (
    .clock(clock), .reset(reset), .reset_tile(reset_tile), .tileSel_ext(7'd0),
    .uart_rxd(uart_rxd), .uart_txd(uart_txd), .i2c_scl_oe_n(scl),
    .i2c_sda_oe_n(sda_release), .i2c_sda_in(sda), .btn(8'd0), .dip(8'd0),
    .customIn(16'd0), .tile_reset(tile_reset), .tile_ram_rdata(tile_data),
    .tile_ram_addr({addr,addr}), .tile_ram_wen(2'b00), .tile_ram_wdata(16'd0),
    .tile_led(16'd0), .tile_led_update(2'd0), .tile_hex0(8'd0), .tile_hex1(8'd0),
    .tile_hex_update(2'd0), .tile_custom_out(32'd0)
  );
  at24c04_model chip(clock, scl, sda, slave_low);

  task restart;
    @(negedge clock);
    reset = 1;
    repeat (8) @(negedge clock);
    reset = 0;
  endtask
  task uart(input [7:0] value);
    reg [9:0] frame;
    frame = {1'b1, value, 1'b0};
    for (int i = 0; i < 10; i++) begin
      uart_rxd = frame[i];
      repeat (CPB) @(negedge clock);
    end
  endtask
  task expect_tx(input [7:0] expected);
    reg [7:0] value;
    @(negedge uart_txd);
    repeat (CPB + CPB/2) @(negedge clock);
    for (int i = 0; i < 8; i++) begin
      value[i] = uart_txd;
      repeat (CPB) @(negedge clock);
    end
    if (value !== expected) $fatal(1,"UART got %h expected %h",value,expected);
  endtask
  task readback(input [7:0] address, expected);
    fork
      begin uart("R"); uart(address); end
      expect_tx(expected);
    join
  endtask
  task ee(input bit writing, input [15:0] address, input [7:0] data, status);
    fork
      begin
        uart(writing ? "E" : "e");
        uart(address[15:8]); uart(address[7:0]);
        if (writing) uart(data);
      end
      begin
        expect_tx(status);
        if (!writing && status == 0) expect_tx(data);
      end
    join
  endtask
  task check_ram(input bit slot, image);
    reg [7:0] expected;
    for (int i = 0; i < 256; i++) begin
      addr = i;
      expected = image ? (i ^ 8'ha7) : 0;
      #1;
      if (tile_data[slot] !== expected) $fatal(1,"RAM[%h]=%h expected %h",addr,tile_data[slot],expected);
    end
  endtask

  bit require_hold;
  always @(posedge clock)
    if (require_hold && tile_reset !== 2'b11) $fatal(1,"premature Tile release");

  integer start_reads, start_stops;
  initial begin
    for (int i = 0; i < 512; i++) chip.mem[i] = 8'hff;
    chip.mem[0] = 8'ha5;
    chip.mem[1] = 1;
    restart();
    wait (tile_reset == 2'b01); // V1 header and erased extension
    check_ram(1,0);
    chip.mem[2] = 0;
    chip.mem[3] = "S";
    chip.mem[4] = "R";
    chip.mem[5] = 1;
    // Python binascii.crc_hqx(bytes(i ^ 0xa7 for i in range(256)), 0xffff)
    chip.mem[6] = 8'h6d;
    chip.mem[7] = 8'h26;
    for (int i = 0; i < 256; i++) chip.mem[256+i] = i ^ 8'ha7;
    restart();
    wait (tile_reset == 2'b01);
    check_ram(1,0);
    if (chip.image_reads != 0) $fatal(1,"disabled loader read upper block");

    chip.mem[2] = 1;
    chip.mem[5] = 2;
    restart();
    wait (tile_reset == 2'b01);
    check_ram(1,0);
    if (chip.image_reads != 0) $fatal(1,"unknown version read upper block");
    chip.mem[5] = 1;
    chip.busy_probes = 4; // a previous selection write is still completing
    restart();
    require_hold = 1;
    wait (chip.image_reads == 32);
    uart("W"); uart(0); uart(8'h99); uart("T"); // boot owns SRAM
    wait (slave_low);
    restart(); // EEPROM was still transmitting
    do @(posedge clock); while (!(dut.image_wen && dut.image_addr == 0));
    start_reads = chip.image_reads - 1;
    start_stops = chip.image_stops;
    // The W opcode arrives while boot owns SRAM, its operands after release.
    // Even this split command must be discarded as a unit.
    fork
      begin
        wait (chip.image_reads >= start_reads + 246);
        uart("W");
        wait (chip.image_stops > start_stops);
        uart(0); uart(8'hbb);
      end
      begin
        wait (chip.image_stops > start_stops);
        require_hold = 0;
      end
    join
    wait (tile_reset == 2'b01);
    if (chip.image_reads != start_reads+256) $fatal(1,"incorrect image read length: end=%0d before=%0d",chip.image_reads,start_reads);
    check_ram(1,1);
    readback(8'hff,8'h58);

    chip.mem[511] ^= 1;
    restart();
    require_hold = 1;
    wait (dut.recovery_hold);
    wait (!dut.init_active);
    check_ram(1,0);
    uart("T");
    repeat (20) @(negedge clock);
    uart("W"); uart(8'hfa); uart(8'hb5);
    readback(8'hfa,8'hb5);
    require_hold = 0;
    uart("T");
    wait (tile_reset == 2'b01);
    addr = 8'hfa;
    #1;
    if (tile_data[1] !== 8'hb5) $fatal(1,"manual recovery failed");

    chip.upper_present = 0;
    restart();
    wait (dut.recovery_hold && dut.init_active);
    wait (!dut.init_active);
    if (tile_reset !== 2'b11) $fatal(1,"missing upper block released tile");
    check_ram(1,0);
    uart("S"); uart(0);
    wait (chip.mem[1] == 0);
    wait (!dut.eeprom_busy);
    if (chip.mem[2] != 1 || chip.mem[3] != "S") $fatal(1,"S damaged header");

    chip.present = 0;
    restart();
    wait (tile_reset == 2'b10);
    check_ram(0,0);
    // EEPROM commands return explicit failures, leave SRAM undisturbed, and
    // cannot truncate an out-of-range address into a valid EEPROM location.
    ee(0,0,0,2);
    ee(1,0,0,2);
    chip.present = 1;
    chip.upper_present = 1;
    ee(1,16'h0200,8'h59,1);
    ee(0,0,8'ha5,0);
    uart("E"); uart(0); uart(0);
    repeat (2600) @(negedge clock);
    ee(0,0,8'ha5,0);
    ee(1,2,0,0);
    ee(1,1,1,0);
    ee(1,255,8'hb4,0);
    ee(0,255,8'hb4,0);
    chip.busy_after_write = 3;
    ee(1,256,8'ha7,0);
    if (chip.busy_probes != 0) $fatal(1,"write reply before polling finished");
    chip.busy_after_write = 256;
    ee(1,256,8'ha7,2); // polling deadline
    chip.busy_after_write = 0;
    chip.busy_probes = 0;
    for (int i = 0; i < 256; i++) ee(1,256+i,i ^ 8'ha7,0);
    ee(0,256,8'ha7,0);
    ee(0,511,8'h58,0);
    ee(1,2,1,0);
    check_ram(0,0);
    restart();
    // Queue a host read during boot. The same I2C master finishes boot first.
    ee(0,2,1,0);
    wait (tile_reset == 2'b01);
    check_ram(1,1);
    $display("PASS optional AT24C04 boot and UART recovery");
    $finish;
  end
  initial begin
    #100000000;
    $fatal(1,"timeout: reads=%0d reset=%b busy=%b recovery=%b",chip.image_reads,tile_reset,dut.boot_busy,dut.recovery_hold);
  end
endmodule
