module uart_tx #(
  parameter CLKS_PER_BIT = 104
) (
  input  wire       clk,
  input  wire       rst_n,
  input  wire [7:0] tx_data,
  input  wire       tx_valid,
  output reg        txd,
  output wire       tx_busy
);
  localparam [1:0] IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;
  localparam TMR_W = $clog2(CLKS_PER_BIT);

  reg [1:0]       state;
  reg [TMR_W-1:0] tmr;
  reg [2:0]       bit_idx;
  reg [7:0]       shift;

  assign tx_busy = (state != IDLE);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state   <= IDLE;
      tmr     <= {TMR_W{1'b0}};
      bit_idx <= 3'd0;
      shift   <= 8'h00;
      txd     <= 1'b1;
    end else begin
      case (state)
        IDLE: begin
          txd <= 1'b1;
          if (tx_valid) begin
            shift <= tx_data;
            txd   <= 1'b0;
            tmr   <= TMR_W'(CLKS_PER_BIT - 1);
            state <= START;
          end
        end
        START: begin
          if (tmr == 0) begin
            txd     <= shift[0];
            shift   <= {1'b1, shift[7:1]};
            bit_idx <= 3'd0;
            tmr     <= TMR_W'(CLKS_PER_BIT - 1);
            state   <= DATA;
          end else begin
            tmr <= tmr - 1'b1;
          end
        end
        DATA: begin
          if (tmr == 0) begin
            tmr <= TMR_W'(CLKS_PER_BIT - 1);
            if (bit_idx == 3'd7) begin
              txd   <= 1'b1;
              state <= STOP;
            end else begin
              bit_idx <= bit_idx + 3'd1;
              txd     <= shift[0];
              shift   <= {1'b1, shift[7:1]};
            end
          end else begin
            tmr <= tmr - 1'b1;
          end
        end
        STOP: begin
          if (tmr == 0) begin
            state <= IDLE;
          end else begin
            tmr <= tmr - 1'b1;
          end
        end
        default: state <= IDLE;
      endcase
    end
  end
endmodule
