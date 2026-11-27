module uart_rx #(
  parameter CLKS_PER_BIT = 104
) (
  input  wire       clk,
  input  wire       rst_n,
  input  wire       rxd,
  output reg  [7:0] rx_data,
  output reg        rx_valid
);
  localparam [1:0] IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;
  localparam TMR_W = $clog2(CLKS_PER_BIT);

  (* ASYNC_REG = "TRUE" *) reg [1:0] sync_r;
  reg             rxd_d;
  reg [1:0]       state;
  reg [TMR_W-1:0] tmr;
  reg [2:0]       bit_idx;
  reg [7:0]       shift;

  wire rxd_s      = sync_r[1];
  wire start_edge = rxd_d & ~rxd_s;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sync_r   <= 2'b11;
      rxd_d    <= 1'b1;
      state    <= IDLE;
      tmr      <= {TMR_W{1'b0}};
      bit_idx  <= 3'd0;
      shift    <= 8'h00;
      rx_data  <= 8'h00;
      rx_valid <= 1'b0;
    end else begin
      sync_r   <= {sync_r[0], rxd};
      rxd_d    <= rxd_s;
      rx_valid <= 1'b0;
      case (state)
        IDLE: begin
          if (start_edge) begin
            state <= START;
            tmr   <= TMR_W'(CLKS_PER_BIT / 2 - 1);
          end
        end
        START: begin
          if (tmr == 0) begin
            if (!rxd_s) begin
              state   <= DATA;
              tmr     <= TMR_W'(CLKS_PER_BIT - 1);
              bit_idx <= 3'd0;
            end else begin
              state <= IDLE;
            end
          end else begin
            tmr <= tmr - 1'b1;
          end
        end
        DATA: begin
          if (tmr == 0) begin
            shift <= {rxd_s, shift[7:1]};
            tmr   <= TMR_W'(CLKS_PER_BIT - 1);
            if (bit_idx == 3'd7) begin
              state <= STOP;
            end else begin
              bit_idx <= bit_idx + 3'd1;
            end
          end else begin
            tmr <= tmr - 1'b1;
          end
        end
        STOP: begin
          if (tmr == 0) begin
            state <= IDLE;
            if (rxd_s) begin
              rx_data  <= shift;
              rx_valid <= 1'b1;
            end
          end else begin
            tmr <= tmr - 1'b1;
          end
        end
        default: state <= IDLE;
      endcase
    end
  end
endmodule
