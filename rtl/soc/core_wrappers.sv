module TimmoCoreTile (
  input  logic        clock,
  input  logic        reset,
  input  logic        core_en,
  output logic [7:0]  io_led,
  output logic        io_ledUpdate,
  input  logic [7:0]  io_btn,
  input  logic [7:0]  io_dip,
  output logic [3:0]  io_hex7seg_0,
  output logic [3:0]  io_hex7seg_1,
  output logic        io_hex7segUpdate,
  output logic [15:0] io_customOut,
  input  logic [15:0] io_customIn,
  output logic [7:0]  io_ramAddr,
  output logic        io_ramWen,
  output logic [7:0]  io_ramWdata,
  input  logic [7:0]  io_ramRdata
);
  logic [7:0] core_led;
  logic [7:0] core_seg8;
  logic [7:0] core_imem_addr;
  logic [7:0] previous_led;
  logic [7:0] previous_seg8;

  scpu u_core (
    .clk       (clock),
    .rst_n     (~reset),
    .en        (core_en),
    .button    (io_btn[4:0]),
    .sw        (io_dip),
    .led       (core_led),
    .seg8      (core_seg8),
    .imem_addr (core_imem_addr),
    .imem_data (io_ramRdata),
    .pc_dbg    (),
    .instr_dbg (),
    .jmp_dbg   (),
    .r0_dbg    (),
    .r1_dbg    (),
    .r2_dbg    (),
    .r3_dbg    ()
  );

  always_ff @(posedge clock) begin
    if (reset) begin
      previous_led  <= 8'h00;
      previous_seg8 <= 8'h00;
      io_ledUpdate  <= 1'b0;
      io_hex7segUpdate <= 1'b0;
    end else if (core_en) begin
      io_ledUpdate <= (core_led != previous_led);
      io_hex7segUpdate <= (core_seg8 != previous_seg8);
      previous_led  <= core_led;
      previous_seg8 <= core_seg8;
    end
  end

  assign io_led        = core_led;
  assign io_hex7seg_0  = core_seg8[3:0];
  assign io_hex7seg_1  = core_seg8[7:4];
  assign io_customOut  = 16'h0000;
  assign io_ramAddr    = core_imem_addr;
  assign io_ramWen     = 1'b0;
  assign io_ramWdata   = 8'h00;

  // The timmo core has no custom input path; keep this input explicitly consumed.
  logic unused_custom_input;
  assign unused_custom_input = ^io_customIn;
endmodule

module SwxCoreTile (
  input  logic        clock,
  input  logic        reset,
  input  logic        core_en,
  output logic [7:0]  io_led,
  output logic        io_ledUpdate,
  input  logic [7:0]  io_btn,
  input  logic [7:0]  io_dip,
  output logic [3:0]  io_hex7seg_0,
  output logic [3:0]  io_hex7seg_1,
  output logic        io_hex7segUpdate,
  output logic [15:0] io_customOut,
  input  logic [15:0] io_customIn,
  output logic [7:0]  io_ramAddr,
  output logic        io_ramWen,
  output logic [7:0]  io_ramWdata,
  input  logic [7:0]  io_ramRdata
);
  logic [7:0] imem_addr;
  logic       dev_req;
  logic       dev_we;
  logic [2:0] dev_idx;
  logic [7:0] dev_wdata;
  logic [7:0] dev_rdata;
  logic [7:0] led_reg;
  logic [7:0] hex_reg;
  logic [15:0] custom_reg;
  logic led_pulse;
  logic hex_pulse;

  ScpuCore u_core (
    .clock      (clock),
    .reset      (reset),
    .en         (core_en),
    .imem_addr  (imem_addr),
    .imem_rdata (io_ramRdata),
    .dev_req    (dev_req),
    .dev_we     (dev_we),
    .dev_idx    (dev_idx),
    .dev_wdata  (dev_wdata),
    .dev_rdata  (dev_rdata)
  );

  always_comb begin
    case (dev_idx)
      3'd0: dev_rdata = led_reg;
      3'd1: dev_rdata = hex_reg;
      3'd2: dev_rdata = io_btn;
      3'd3: dev_rdata = io_dip;
      3'd4: dev_rdata = io_customIn[7:0];
      3'd5: dev_rdata = io_customIn[15:8];
      3'd6: dev_rdata = custom_reg[7:0];
      3'd7: dev_rdata = custom_reg[15:8];
      default: dev_rdata = 8'h00;
    endcase
  end

  always_ff @(posedge clock) begin
    if (reset) begin
      led_reg    <= 8'h00;
      hex_reg    <= 8'h00;
      custom_reg <= 16'h0000;
      led_pulse  <= 1'b0;
      hex_pulse  <= 1'b0;
    end else if (core_en) begin
      led_pulse <= 1'b0;
      hex_pulse <= 1'b0;
      if (dev_req && dev_we) begin
        case (dev_idx)
          3'd0: begin
            led_reg   <= dev_wdata;
            led_pulse <= 1'b1;
          end
          3'd1: begin
            hex_reg   <= dev_wdata;
            hex_pulse <= 1'b1;
          end
          3'd6: custom_reg[7:0]  <= dev_wdata;
          3'd7: custom_reg[15:8] <= dev_wdata;
          default: begin end
        endcase
      end
    end
  end

  assign io_led           = led_reg;
  assign io_ledUpdate     = led_pulse;
  assign io_hex7seg_0     = hex_reg[3:0];
  assign io_hex7seg_1     = hex_reg[7:4];
  assign io_hex7segUpdate = hex_pulse;
  assign io_customOut     = custom_reg;
  assign io_ramAddr       = imem_addr;
  assign io_ramWen        = 1'b0;
  assign io_ramWdata      = 8'h00;
endmodule
