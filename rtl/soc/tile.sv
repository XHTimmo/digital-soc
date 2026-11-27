/* verilator lint_off DECLFILENAME */
/* verilator lint_off UNUSEDSIGNAL */
// Tile0 hosts the timmo core; Tile1 hosts the modular swx core.
module Tile0 (
  input  wire        clock,
  input  wire        reset,
  input  wire        core_en,
  output wire [7:0]  io_led,
  output wire        io_ledUpdate,
  input  wire [7:0]  io_btn,
  input  wire [7:0]  io_dip,
  output wire [3:0]  io_hex7seg_0,
  output wire [3:0]  io_hex7seg_1,
  output wire        io_hex7segUpdate,
  output wire [15:0] io_customOut,
  input  wire [15:0] io_customIn,
  output wire [7:0]  io_ramAddr,
  output wire        io_ramWen,
  output wire [7:0]  io_ramWdata,
  input  wire [7:0]  io_ramRdata
);
  TimmoCoreTile u_core (
    .clock(clock), .reset(reset), .core_en(core_en),
    .io_led(io_led), .io_ledUpdate(io_ledUpdate),
    .io_btn(io_btn), .io_dip(io_dip),
    .io_hex7seg_0(io_hex7seg_0), .io_hex7seg_1(io_hex7seg_1),
    .io_hex7segUpdate(io_hex7segUpdate), .io_customOut(io_customOut),
    .io_customIn(io_customIn), .io_ramAddr(io_ramAddr),
    .io_ramWen(io_ramWen), .io_ramWdata(io_ramWdata),
    .io_ramRdata(io_ramRdata)
  );
endmodule

module Tile1 (
  input  wire        clock,
  input  wire        reset,
  input  wire        core_en,
  output wire [7:0]  io_led,
  output wire        io_ledUpdate,
  input  wire [7:0]  io_btn,
  input  wire [7:0]  io_dip,
  output wire [3:0]  io_hex7seg_0,
  output wire [3:0]  io_hex7seg_1,
  output wire        io_hex7segUpdate,
  output wire [15:0] io_customOut,
  input  wire [15:0] io_customIn,
  output wire [7:0]  io_ramAddr,
  output wire        io_ramWen,
  output wire [7:0]  io_ramWdata,
  input  wire [7:0]  io_ramRdata
);
  SwxCoreTile u_core (
    .clock(clock), .reset(reset), .core_en(core_en),
    .io_led(io_led), .io_ledUpdate(io_ledUpdate),
    .io_btn(io_btn), .io_dip(io_dip),
    .io_hex7seg_0(io_hex7seg_0), .io_hex7seg_1(io_hex7seg_1),
    .io_hex7segUpdate(io_hex7segUpdate), .io_customOut(io_customOut),
    .io_customIn(io_customIn), .io_ramAddr(io_ramAddr),
    .io_ramWen(io_ramWen), .io_ramWdata(io_ramWdata),
    .io_ramRdata(io_ramRdata)
  );
endmodule
/* verilator lint_on UNUSEDSIGNAL */
/* verilator lint_on DECLFILENAME */
