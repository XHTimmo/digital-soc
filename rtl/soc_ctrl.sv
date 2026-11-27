// Command parser for UART-based SoC control.
//   'S'(0x53) + tile        -> latch tile select (takes over from tileSel_ext)
//   'W'(0x57) + addr + data -> enter load mode and write shared RAM
//   'R'(0x52) + addr        -> send back RAM[addr] via uart_tx
//   'E'/ 'e' + high + low [+ data] -> EEPROM byte write / read with status
//   'D'(0x44) + pace        -> core pace select (session-only, not persisted)
//   'T'(0x54)               -> pulse tile reset (both tiles, 8 clocks);
//                              selection, pace and RAM are preserved
//                              and load mode ends (explicit program start)
// After boot, receiving W holds all tiles in reset, including gaps between
// commands. Only T or system reset leaves load mode. S/D/boot override and a
// command timeout never start a partially loaded program.
// Incomplete command arguments expire after CMD_TIMEOUT_CYCLES without a
// received byte. The byte at the deadline wins over timeout. At 12 MHz the
// production default is 100 ms. Completed commands are not rolled back.
//
// rst_n is the system reset (power-on reset on silicon): everything here,
// including the tile-select latch, is reset by it. Tile-level restarts
// (MPSoCDigital's reset_tile or the UART 'T' command) do not reach this
// module, so a tile restart never drops the UART-selected tile.
//
// Core pace divider: core_en pulses once every 2^(17+pace_sel) clocks for
// pace_sel = 0..6 (about 91.6 Hz .. 1.4 Hz at 12 MHz); pace_sel = 7 runs the
// tiles at full clock speed. Tiles only advance state while core_en is high,
// so the control plane (UART/I2C/RAM) stays at full speed while the cores
// crawl at a human-observable rate.
module soc_ctrl #(
  // {valid, tile[6:0]} loaded into the selection latch at reset. The EEPROM
  // boot read may override this right after power-on; 'S' overrides in-session
  // and is also written back to the EEPROM (store_req/store_ack).
  parameter [7:0] DEFAULT_SEL = 8'h00,
  // Reset value of pace_sel: 5 -> one enable tick every 2^22 clocks
  // (about 2.9 Hz at 12 MHz).
  parameter [2:0] PACE_SEL_INIT = 3'd5,
  parameter integer CMD_TIMEOUT_CYCLES = 1200000
) (
  input  wire       clk,
  input  wire       rst_n,
  input  wire [7:0] rx_data,
  input  wire       rx_valid,
  input  wire       ram_boot_busy,
  input  wire [7:0] ram_rdata,
  input  wire       tx_busy,
  input  wire [6:0] boot_tile,
  input  wire       boot_override,
  input  wire       store_ack,
  output reg        store_req,
  output reg        host_req, host_write,
  output reg  [8:0] host_addr,
  output reg  [7:0] host_wdata,
  input wire        host_done, host_error,
  input wire  [7:0] host_rdata,
  output reg  [6:0] ctrl_sel,
  output reg        ctrl_sel_valid,
  output reg        ram_wen,
  output reg  [7:0] ram_waddr,
  output reg  [7:0] ram_wdata,
  output reg  [7:0] ram_raddr,
  output reg  [7:0] tx_data,
  output reg        tx_valid,
  output reg        core_en,
  output reg        tile_rst_req,
  output reg        load_active
);
  typedef enum logic [3:0] {
    S_CMD, S_SEL, S_WADDR, S_WDATA, S_RADDR, S_RSEND, S_PACE,
    S_EHIGH, S_ELOW, S_EDATA, S_EISSUE, S_EWAIT, S_ESTATUS, S_EREPLY
  } command_state_t;
  localparam [7:0] EE_OK = 0, EE_BAD_ADDR = 1, EE_IO_ERROR = 2;
  reg bad_addr;
  reg [7:0] reply_status, reply_data;
  localparam [2:0] PACE_FULL = 3'd7;

  command_state_t state;
  reg [22:0] pace_cnt;
  reg [2:0]  pace_sel;
  reg [3:0]  tile_rst_cnt;
  reg uart_selected;
  localparam integer TIMEOUT_W = CMD_TIMEOUT_CYCLES > 1 ? $clog2(CMD_TIMEOUT_CYCLES) : 1;
  reg [TIMEOUT_W-1:0] cmd_wait_count;
  wire waiting_for_arg = (state == S_SEL) || (state == S_WADDR) ||
                         (state == S_WDATA) || (state == S_RADDR) || (state == S_PACE) ||
                         (state == S_EHIGH) || (state == S_ELOW) || (state == S_EDATA);
  wire cmd_timeout = waiting_for_arg && !rx_valid &&
                     (cmd_wait_count == TIMEOUT_W'(CMD_TIMEOUT_CYCLES - 1));

  // pace_sel 0..6 -> mask 2^17..2^23 - 1; pace_sel 7 bypasses the divider.
  // 23'd1 << 23 truncates to zero in 23 bits, yielding the all-ones mask.
  wire [4:0]  pace_shift = {2'b00, pace_sel} + 5'd17;
  wire [22:0] pace_mask  = (23'd1 << pace_shift) - 23'd1;
  wire        pace_tick  = (pace_sel == PACE_FULL) ||
                           ((pace_cnt & pace_mask) == pace_mask);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state          <= S_CMD;
      host_req       <= 1'b0;
      host_write     <= 1'b0;
      host_addr      <= 9'd0;
      host_wdata     <= 8'd0;
      bad_addr       <= 1'b0;
      reply_status   <= EE_OK;
      reply_data     <= 8'd0;
      ctrl_sel       <= DEFAULT_SEL[6:0];
      ctrl_sel_valid <= DEFAULT_SEL[7];
      ram_wen        <= 1'b0;
      ram_waddr      <= 8'h00;
      ram_wdata      <= 8'h00;
      ram_raddr      <= 8'h00;
      tx_data        <= 8'h00;
      tx_valid       <= 1'b0;
      store_req      <= 1'b0;
      pace_cnt       <= 23'd0;
      pace_sel       <= PACE_SEL_INIT;
      core_en        <= 1'b0;
      tile_rst_req   <= 1'b0;
      tile_rst_cnt   <= 4'd0;
      load_active    <= 1'b0;
      cmd_wait_count <= '0;
      uart_selected  <= 1'b0;
    end else begin
      ram_wen  <= 1'b0;
      tx_valid <= 1'b0;
      if (!waiting_for_arg || rx_valid || cmd_timeout)
        cmd_wait_count <= '0;
      else
        cmd_wait_count <= cmd_wait_count + 1'b1;
      // Free-running pace divider; changing pace_sel takes effect on the next
      // tick and only stretches or shortens the current interval once.
      pace_cnt <= pace_cnt + 23'd1;
      core_en  <= pace_tick;
      // 'T' tile-reset pulse: 8 clocks wide, then self-clears.
      if (tile_rst_cnt != 4'd0) begin
        tile_rst_cnt <= tile_rst_cnt - 4'd1;
        if (tile_rst_cnt == 4'd1) tile_rst_req <= 1'b0;
      end
      // EEPROM boot override lands once right after power-on
      if (boot_override && !uart_selected) begin
        ctrl_sel       <= boot_tile;
        ctrl_sel_valid <= 1'b1;
      end
      // Busy also covers boot and old writes, so it cannot acknowledge a new
      // request. A later S wins over ack on the same cycle; pending selections
      // coalesce to the latest value while the EEPROM finishes its old write.
      if (store_ack) store_req <= 1'b0;
      if (cmd_timeout) begin
        state <= S_CMD;
        ram_waddr <= 8'h00;
        ram_wdata <= 8'h00;
      end else case (state)
        S_CMD: begin
          if (rx_valid) begin
            case (rx_data)
              "E", "e": begin
                host_write <= rx_data == "E";
                state <= S_EHIGH;
              end
              8'h53:   state <= S_SEL;
              8'h57: begin
                state <= S_WADDR;
                // Consume both operands even if boot owns RAM at the opcode.
                load_active <= !ram_boot_busy;
              end
              8'h52:   state <= S_RADDR;
              8'h44:   state <= S_PACE;
              8'h54: begin
                tile_rst_req <= 1'b1;
                tile_rst_cnt <= 4'd8;
                load_active <= 1'b0;
              end
              default: state <= S_CMD;
            endcase
          end
        end
        S_SEL: begin
          if (rx_valid) begin
            ctrl_sel       <= rx_data[6:0];
            ctrl_sel_valid <= 1'b1;
            uart_selected  <= 1'b1;
            store_req      <= 1'b1;    // persist to EEPROM
            state          <= S_CMD;
          end
        end
        S_WADDR: begin
          if (rx_valid) begin
            ram_waddr <= rx_data;
            state     <= S_WDATA;
          end
        end
        S_WDATA: begin
          if (rx_valid) begin
            ram_wdata <= rx_data;
            ram_wen   <= load_active;
            state     <= S_CMD;
          end
        end
        S_RADDR: begin
          if (rx_valid) begin
            ram_raddr <= rx_data;
            state     <= S_RSEND;
          end
        end
        S_RSEND: begin
          tx_data <= ram_rdata;
          if (!tx_busy) begin
            tx_valid <= 1'b1;
            state    <= S_CMD;
          end
        end
        S_EHIGH: if (rx_valid) begin
          bad_addr <= rx_data > 1;
          host_addr[8] <= rx_data[0];
          state <= S_ELOW;
        end
        S_ELOW: if (rx_valid) begin
          host_addr[7:0] <= rx_data;
          if (host_write) state <= S_EDATA;
          else state <= S_EISSUE;
        end
        S_EDATA: if (rx_valid) begin
          host_wdata <= rx_data;
          state <= S_EISSUE;
        end
        S_EISSUE: begin
          if (bad_addr) begin
            reply_status <= EE_BAD_ADDR;
            state <= S_ESTATUS;
          end else begin
            host_req <= 1'b1;
            state <= S_EWAIT;
          end
        end
        S_EWAIT: if (host_done) begin
          host_req <= 1'b0;
          reply_status <= host_error ? EE_IO_ERROR : EE_OK;
          reply_data <= host_rdata;
          state <= S_ESTATUS;
        end
        S_ESTATUS: if (!tx_busy) begin
          tx_data <= reply_status;
          tx_valid <= 1'b1;
          if (!host_write && reply_status == EE_OK) state <= S_EREPLY;
          else state <= S_CMD;
        end
        S_EREPLY: if (!tx_busy && !tx_valid) begin
          tx_data <= reply_data;
          tx_valid <= 1'b1;
          state <= S_CMD;
        end
        S_PACE: begin
          if (rx_valid) begin
            pace_sel <= rx_data[2:0];
            state    <= S_CMD;
          end
        end
        default: state <= S_CMD;
      endcase
    end
  end
endmodule
