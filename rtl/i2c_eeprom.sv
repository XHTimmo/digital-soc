// AT24C04C boot reader and persistent Tile selector (A1/A2 grounded).
// The byte engine is shared by both EEPROM blocks and selection writes.
// Open-drain emulation: scl_oe_n/sda_oe_n == 0 drives the line low,
// 1 releases it (external pull-up).
module i2c_eeprom #(
  parameter TICK_DIV = 10,   // clk cycles per I2C engine tick (10 @ 12 MHz
                             // -> 400 kHz SCL); one SCL low+high is 3 ticks
  parameter BOOT_WAIT = 64   // engine ticks to wait after reset
) (
  input  wire       clk,
  input  wire       rst_n,
  output reg        scl_oe_n,
  output reg        sda_oe_n,
  input  wire       sda_i,
  output reg        boot_override,
  output reg  [6:0] boot_tile,
  input  wire       store_req,
  input  wire [6:0] store_tile,
  // The parser holds a complete request and its operands until host_done.
  input  wire       host_req, host_write,
  input  wire [8:0] host_addr,
  input  wire [7:0] host_wdata,
  output wire       host_done,
  output reg        host_error,
  output wire [7:0] host_rdata,
  output reg        busy,
  output wire       store_ack,
  output reg        boot_busy,
  output wire       image_wen,
  output wire [7:0] image_addr, image_data,
  output wire       image_failed
);
  localparam [1:0] OP_START = 2'd0, OP_STOP = 2'd1, OP_TX = 2'd2, OP_RX = 2'd3;

  localparam [2:0] E_IDLE = 3'd0, E_START = 3'd1, E_STOP = 3'd2,
                   E_TX = 3'd3, E_RX = 3'd4;

  reg [2:0]  eng;
  reg [3:0]  bcnt;
  reg [1:0]  half;
  reg [7:0]  eng_tx;
  reg [7:0]  eng_rx;
  reg        eng_rxnak;
  reg        eng_go;
  reg [1:0]  eng_op;
  reg        eng_ack;
  reg        eng_done;
  reg [15:0] tick;

  localparam SQ_IDLE = 1'b0, SQ_RUN = 1'b1;
  reg        sq;
  reg        sq_store, host_active, retry_poll;
  reg [3:0]  sq_step;
  // Both blocks use a random read from offset zero followed by sequential RX.
  localparam [3:0] READ_DATA = 5, READ_STOP = 6,
                   RECOVERY_START = 7, RECOVERY_CLOCKS = 8, RECOVERY_STOP = 9;
  reg        image_block, read_aborted;
  reg [7:0]  read_index;
  reg        tile_magic, auto_enable, header_valid;
  reg [15:0] expected_crc, crc;
  function automatic [15:0] crc16_byte(input [15:0] current, input [7:0] data);
    reg [15:0] value;
    value = current ^ {data, 8'h00};
    for (integer bitno = 0; bitno < 8; bitno++)
      value = (value << 1) ^ (value[15] ? 16'h1021 : 16'h0000);
    crc16_byte = value;
  endfunction
  reg [15:0] boot_cnt;
  reg [7:0]  poll_cnt;
  reg [6:0]  stored_tile;

  wire tick_now = (tick == 16'd0);

  wire read_complete = tick_now && sq == SQ_RUN && !sq_store && !host_active && eng_done;
  wire last_byte = read_index == (image_block ? 8'hff : 8'd7);
  assign image_wen = read_complete && image_block && sq_step == READ_DATA;
  assign image_addr = read_index;
  assign image_data = eng_rx;
  assign image_failed = read_complete && image_block && sq_step == READ_STOP &&
                        (read_aborted || crc != expected_crc);

  wire transaction_end = sq_store ? (sq_step == 8 && !retry_poll) : (sq_step == READ_STOP);
  assign host_done = tick_now && eng_done && sq == SQ_RUN && host_active && transaction_end;
  assign host_rdata = eng_rx;
  wire upper_block = host_active ? host_addr[8] : (!sq_store && image_block);
  wire [7:0] word_addr = host_active ? host_addr[7:0] : 8'h00;
  wire [7:0] first_write_byte = host_active ? host_wdata : 8'ha5;

  // sda_i is asynchronous to clk; double-flop it before the engine samples it.
  (* ASYNC_REG = "TRUE" *) reg [1:0] sda_sync;
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) sda_sync <= 2'b11;
    else sda_sync <= {sda_sync[0], sda_i};
  end
  wire sda_s = sda_sync[1];

  // Both producer and consumer observe acceptance on the SAME clock edge.
  // Delaying ack by a register would erase a newer S arriving exactly when
  // the old payload is accepted. soc_ctrl gives that new S priority over ack.
  assign store_ack = rst_n && tick_now && (sq == SQ_IDLE) &&
                     (boot_cnt > BOOT_WAIT) && store_req;

  // step program: boot read -> then done; store write -> ack poll -> done
  function automatic [1:0] step_op(input sq_store_, input [3:0] step);
    if (!sq_store_) begin
      // Initial bus recovery also terminates a read interrupted by SoC reset.
      casez (step)
        4'd0, 4'd3, RECOVERY_START: step_op = OP_START;
        4'd1, 4'd2, 4'd4: step_op = OP_TX;
        READ_DATA, RECOVERY_CLOCKS: step_op = OP_RX;
        default: step_op = OP_STOP;
      endcase
    end else begin
      // 0 START, 1 TX A0, 2 TX 00, 3 TX A5, 4 TX tile, 5 STOP,
      // 6 START, 7 TX A0 (poll), 8 STOP
      casez (step)
        4'd0, 4'd6: step_op = OP_START;
        4'd5, 4'd8: step_op = OP_STOP;
        default: step_op = OP_TX;
      endcase
    end
  endfunction

  // Data for the current TX operation. The read sequence repeats START
  // before sending the device address with its read bit set.
  wire [7:0] device_address = {6'b101000, upper_block, 1'b0};
  reg [7:0] next_tx_byte;
  always @* begin
    case (sq_step)
      2: next_tx_byte = word_addr;
      3: next_tx_byte = first_write_byte;
      4: next_tx_byte = sq_store ? {1'b0, stored_tile} : (device_address | 8'h01);
      default: next_tx_byte = device_address;
    endcase
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      eng           <= E_IDLE;
      eng_go        <= 1'b0;
      eng_op        <= OP_START;
      eng_done      <= 1'b0;
      eng_ack       <= 1'b0;
      eng_rxnak     <= 1'b0;
      eng_tx        <= 8'h00;
      eng_rx        <= 8'h00;
      bcnt          <= 4'd0;
      half          <= 2'd0;
      tick          <= 16'd0;
      scl_oe_n      <= 1'b1;
      sda_oe_n      <= 1'b1;
      sq            <= SQ_IDLE;
      sq_store      <= 1'b0;
      host_active   <= 1'b0;
      host_error    <= 1'b0;
      retry_poll    <= 1'b0;
      sq_step       <= 4'd0;
      boot_busy     <= 1'b1;
      image_block   <= 1'b0;
      read_aborted  <= 1'b0;
      read_index    <= 8'd0;
      tile_magic    <= 1'b0;
      auto_enable   <= 1'b0;
      header_valid  <= 1'b0;
      expected_crc  <= 16'h0000;
      crc           <= 16'hffff;
      boot_cnt      <= 16'd0;
      poll_cnt      <= 8'd0;
      stored_tile   <= 7'd0;
      boot_override <= 1'b0;
      boot_tile     <= 7'd0;
      busy          <= 1'b0;
    end else if (!tick_now) begin
      tick <= tick - 1'b1;
    end else begin
      tick          <= 16'(TICK_DIV - 1);
      eng_done      <= 1'b0;
      boot_override <= 1'b0;

      // ------------------------------------------------ bit/byte engine
      case (eng)
        E_IDLE: begin
          // mid-transaction: hold scl low and keep sda as-is so no spurious
          // edges appear on the bus; free both lines only when truly idle
          if (sq == SQ_RUN) begin
            scl_oe_n <= 1'b0;
          end else begin
            scl_oe_n <= 1'b1;
            sda_oe_n <= 1'b1;
          end
          if (eng_go) begin
            eng_go <= 1'b0;
            half   <= 2'd0;
            case (eng_op)
              OP_START: eng <= E_START;
              OP_STOP: begin
                scl_oe_n <= 1'b0;
                sda_oe_n <= 1'b0;
                eng      <= E_STOP;
              end
              OP_TX: begin
                bcnt <= 4'd9;    // 8 data slots + 1 ACK slot
                eng  <= E_TX;
              end
              default: begin
                bcnt <= 4'd8;
                eng  <= E_RX;
              end
            endcase
          end
        end
        E_START: begin
          if (half == 2'd0) begin
            sda_oe_n <= 1'b1;      // release sda while scl is low
            half     <= 2'd1;
          end else if (half == 2'd1) begin
            scl_oe_n <= 1'b1;      // scl rises
            half     <= 2'd2;
          end else if (half == 2'd2) begin
            sda_oe_n <= 1'b0;      // sda falls while scl high: START
            half     <= 2'd3;
          end else begin
            scl_oe_n <= 1'b0;      // scl low: ready for data bits
            eng_done <= 1'b1;
            eng      <= E_IDLE;
          end
        end
        E_STOP: begin
          if (half == 2'd0) begin
            scl_oe_n <= 1'b1;      // scl rises while sda low
            half     <= 2'd1;
          end else if (half == 2'd1) begin
            sda_oe_n <= 1'b1;      // sda rises: STOP
            half     <= 2'd2;
          end else begin
            eng_done <= 1'b1;
            eng      <= E_IDLE;
          end
        end
        E_TX: begin
          if (half == 2'd0) begin
            scl_oe_n <= 1'b0;
            // bcnt 9..2 = data bits, bcnt 1 = ACK slot (release line)
            sda_oe_n <= (bcnt > 4'd1) ? eng_tx[7] : 1'b1;
            half     <= 2'd1;
          end else if (half == 2'd1) begin
            scl_oe_n <= 1'b1;      // scl high
            half     <= 2'd2;
          end else begin
            scl_oe_n <= 1'b0;      // scl low: slot boundary
            half     <= 2'd0;
            if (bcnt == 4'd1) begin
              eng_ack  <= ~sda_s;  // ACK slot: sample mid-high
              eng_done <= 1'b1;
              eng      <= E_IDLE;
            end else begin
              eng_tx <= {eng_tx[6:0], 1'b0};
              bcnt   <= bcnt - 1'b1;
            end
          end
        end
        E_RX: begin
          if (half == 2'd0) begin
            scl_oe_n <= 1'b0;
            if (bcnt == 4'd0) begin
              sda_oe_n <= eng_rxnak ? 1'b1 : 1'b0;  // drive ACK / release NACK
            end else begin
              sda_oe_n <= 1'b1;
            end
            half <= 2'd1;
          end else if (half == 2'd1) begin
            scl_oe_n <= 1'b1;
            half     <= 2'd2;
          end else begin
            if (bcnt != 4'd0) begin
              eng_rx <= {eng_rx[6:0], sda_s};  // sample mid scl-high
              bcnt   <= bcnt - 1'b1;
            end else begin
              eng_done <= 1'b1;
              eng      <= E_IDLE;
            end
            scl_oe_n <= 1'b0;
            half     <= 2'd0;
          end
        end
        default: eng <= E_IDLE;
      endcase

      // ------------------------------------------------ sequencer
      if (sq == SQ_IDLE) begin
        busy <= 1'b0;
        if (boot_cnt < BOOT_WAIT) begin
          boot_cnt <= boot_cnt + 1'b1;
        end else if (boot_cnt == BOOT_WAIT) begin
          boot_cnt <= boot_cnt + 1'b1;
          busy     <= 1'b1;
          sq_store <= 1'b0;
          sq_step  <= RECOVERY_START;
          sq       <= SQ_RUN;
        end else if (store_req || host_req) begin
          host_active <= !store_req;
          host_error <= 1'b0;
          retry_poll <= 1'b0;
          stored_tile <= store_tile;
          busy     <= 1'b1;
          sq_store <= store_req || host_write;
          sq_step  <= 4'd0;
          poll_cnt <= 8'd0;
          sq       <= SQ_RUN;
        end
      end else if (eng_done) begin
        if (!sq_store) begin
          if (host_active) begin
            if (eng_op == OP_TX && !eng_ack) begin
              host_error <= 1'b1;
              sq_step <= READ_STOP;
            end else if (sq_step == READ_STOP) begin
              host_active <= 1'b0;
              sq <= SQ_IDLE;
              busy <= 1'b0;
            end else begin
              sq_step <= sq_step + 1'b1;
            end
          end else if (sq_step == RECOVERY_STOP) begin
            sq_step <= 4'd0;
          end else if (eng_op == OP_TX && !eng_ack) begin
            read_aborted <= 1'b1;
            sq_step <= READ_STOP;
          end else if (sq_step == READ_DATA) begin
            if (image_block) begin
              crc <= crc16_byte(crc, eng_rx);
            end else begin
              case (read_index)
                0: tile_magic <= eng_rx == 8'ha5;
                1: if (tile_magic && !eng_rx[7]) begin
                  boot_tile <= eng_rx[6:0];
                  boot_override <= 1'b1;
                end
                2: auto_enable <= eng_rx[0];
                3: header_valid <= eng_rx == "S";
                4: header_valid <= header_valid && eng_rx == "R";
                5: header_valid <= header_valid && eng_rx == 1;
                6: expected_crc[15:8] <= eng_rx;
                7: expected_crc[7:0] <= eng_rx;
                default: ;
              endcase
            end
            read_index <= read_index + 1'b1;
            if (last_byte) sq_step <= READ_STOP;
          end else if (sq_step == READ_STOP) begin
            if (!image_block && read_aborted && poll_cnt != 8'hff) begin
              // An EEPROM finishing a write can temporarily NACK after reset.
              poll_cnt <= poll_cnt + 1'b1;
              read_aborted <= 1'b0;
              sq_step <= 4'd0;
            end else if (!image_block && !read_aborted && auto_enable && header_valid) begin
              image_block <= 1'b1;
              read_index <= 8'd0;
              sq_step <= 4'd0;
            end else begin
              boot_busy <= 1'b0;
              busy <= 1'b0;
              sq <= SQ_IDLE;
            end
          end else begin
            sq_step <= sq_step + 1'b1;
          end
        end else if (eng_op == OP_TX && !eng_ack) begin
          // Terminate each NACKed transfer with STOP. Poll only an accepted
          // write, and report a bounded error if the device never becomes ready.
          retry_poll <= sq_step == 7 && poll_cnt != 8'hff;
          host_error <= sq_step != 7 || poll_cnt == 8'hff;
          sq_step <= 8;
        end else if (sq_step == 8 && retry_poll) begin
          poll_cnt <= poll_cnt + 1'b1;
          retry_poll <= 1'b0;
          sq_step <= 6;
        end else if (host_active && sq_step == 3) begin
          // Host writes one byte. The selector writes a second byte in step 4.
          sq_step <= 5;
        end else if (sq_step == 8) begin
          host_active <= 1'b0;
          sq   <= SQ_IDLE;          // write cycle complete
          busy <= 1'b0;
        end else begin
          sq_step <= sq_step + 1'b1;
        end
      end else if (eng == E_IDLE && !eng_go && !eng_done && sq == SQ_RUN) begin
        eng_op    <= step_op(sq_store, sq_step);
        eng_tx    <= next_tx_byte;
        eng_rxnak <= !sq_store && (host_active || sq_step == RECOVERY_CLOCKS || last_byte);
        eng_go    <= 1'b1;
      end
    end
  end
endmodule
