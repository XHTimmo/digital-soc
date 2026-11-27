`timescale 1ns/1ps
// Pin-level model of the AT24C04C commands used by the SoC. Sample after
// master outputs settle. Storage and bus state survive a reset of the SoC.
module at24c04_model(input clock, scl, sda, output reg pull_low = 0);
  reg [7:0] mem [0:511];
  bit present = 1, upper_present = 1;
  integer busy_probes = 0, busy_after_write = 0;
  bit wrote_data;
  integer image_reads = 0, image_stops = 0;
  typedef enum {IDLE, DEVICE, WORD_ADDR, WRITE_DATA, SLAVE_ACK,
                READ_DATA, MASTER_ACK, WAIT_STOP} phase_t;
  phase_t phase = IDLE, after_ack;
  bit prev_scl = 1, prev_sda = 1, upper, ack, ack_clock, image_transaction;
  reg [8:0] addr;
  reg [7:0] shift;
  integer bits;

  always @(negedge clock) begin
    if (scl && prev_scl && prev_sda && !sda) begin
      phase = DEVICE;
      bits = 0;
      pull_low = 0;
    end else if (scl && prev_scl && !prev_sda && sda) begin
      if (image_transaction) image_stops++;
      if (wrote_data) busy_probes = busy_after_write;
      wrote_data = 0;
      image_transaction = 0;
      phase = IDLE;
      pull_low = 0;
    end else if (scl && !prev_scl) begin
      case (phase)
        DEVICE, WORD_ADDR, WRITE_DATA: begin
          shift = {shift[6:0], sda};
          bits++;
          if (bits == 8) begin
            bits = 0;
            ack = 1;
            case (phase)
              DEVICE: begin
                upper = shift[1];
                ack = present && shift[7:2] == 6'b101000 && (!upper || upper_present);
                if (ack && busy_probes > 0) begin
                  ack = 0;
                  busy_probes--;
                end
                after_ack = WORD_ADDR;
                if (shift[0]) begin
                  after_ack = READ_DATA;
                  image_transaction = ack && upper;
                end
              end
              WORD_ADDR: begin
                addr = {upper, shift};
                after_ack = WRITE_DATA;
              end
              WRITE_DATA: begin
                wrote_data = 1;
                mem[addr] = shift;
                addr[3:0]++;
                after_ack = WRITE_DATA;
              end
              default: ;
            endcase
            phase = SLAVE_ACK;
            ack_clock = 0;
          end
        end
        SLAVE_ACK: ack_clock = 1;
        READ_DATA: bits++;
        MASTER_ACK: begin
          if (image_transaction) image_reads++;
          addr++;
          bits = 0;
          if (sda) phase = WAIT_STOP;
          else phase = READ_DATA;
        end
        default: ;
      endcase
    end else if (!scl && prev_scl) begin
      case (phase)
        SLAVE_ACK: begin
          if (!ack_clock) pull_low = ack;
          else begin
            if (ack) phase = after_ack;
            else phase = WAIT_STOP;
            pull_low = 0;
            if (phase == READ_DATA) pull_low = !mem[addr][7];
          end
        end
        READ_DATA: begin
          if (bits == 8) begin
            phase = MASTER_ACK;
            pull_low = 0;
          end else pull_low = !mem[addr][7-bits];
        end
        default: pull_low = 0;
      endcase
    end
    prev_scl = scl;
    prev_sda = sda;
  end
endmodule
