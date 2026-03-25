module uart_rx_fifo (
  input        PCLK,
  input        PRESETn,
  input        RXD,
  input        pop_rx_fifo,
  input        enable,      
  input  [7:0] LCR,        

  output reg        rx_idle,
  output wire [7:0] rx_fifo_out,
  output wire [4:0] rx_fifo_count,
  output reg        push_rx_fifo,
  output            rx_fifo_empty,
  output            rx_fifo_full,
  output reg        rx_overrun,
  output reg        parity_error,
  output reg        framing_error,
  output reg        break_error,
  output reg        time_out
);

  // Internal signals
  reg [3:0] rx_state;
  reg [3:0] bit_counter;        
  reg [7:0] rx_buffer;          // shift register (LSB first)
  reg [7:0] rx_buffer_temp;     // data to push into fifo
  reg       parity_bit;
  reg [3:0] data_bits_expected;
  
  // break & timeout counters
  reg [7:0] count_b;
  reg [9:0] count_t;
  reg [9:0] toc_value;
  wire [7:0] brc_value;

  // FIFO instance
  uart_fifo rx_fifo (.data_in(rx_buffer_temp), .clk(PCLK), .rstn(PRESETn), .push(push_rx_fifo), .pop(pop_rx_fifo), .data_out(rx_fifo_out), .fifo_empty(rx_fifo_empty), .fifo_full(rx_fifo_full), .count(rx_fifo_count));

  //baud pulse
  always @(posedge PCLK) begin
    if (!PRESETn)
      bit_counter <= 4'd0;
    else
      bit_counter <= bit_counter + 4'd1;
  end

  // RX FSM
  localparam IDLE   = 4'b0000,
             START  = 4'b0001,
             BIT0   = 4'b0010,
             BIT1   = 4'b0011,
             BIT2   = 4'b0100,
             BIT3   = 4'b0101,
             BIT4   = 4'b0110,
             BIT5   = 4'b0111,
             BIT6   = 4'b1000,
             BIT7   = 4'b1001,
             PARITY = 4'b1010,
             STOP1  = 4'b1011,
             STOP2  = 4'b1100;

  always @(posedge PCLK) begin
    if (!PRESETn) begin
      rx_state       <= IDLE;
      rx_buffer      <= 8'd0;
      rx_buffer_temp <= 8'd0;
      parity_bit     <= 1'b0;
      data_bits_expected <= 4'd0;
      push_rx_fifo   <= 1'b0;
      parity_error   <= 1'b0;
      framing_error  <= 1'b0;
      rx_overrun     <= 1'b0;
      rx_idle        <= 1'b1;
    end 
    else begin
      push_rx_fifo <= 1'b0;

      // data length (LCR[1:0])
      case (LCR[1:0])
        2'b00: data_bits_expected <= 4'd5;
        2'b01: data_bits_expected <= 4'd6;
        2'b10: data_bits_expected <= 4'd7;
        2'b11: data_bits_expected <= 4'd8;
      endcase

      rx_idle <= (rx_state == IDLE);

      if (enable) begin
        case (rx_state)
          IDLE: if (RXD == 1'b0) rx_state <= START;

          START: if (bit_counter == 4'hf) begin
            if (RXD == 1'b0) begin rx_state <= BIT0; rx_buffer <= 8'h00; end 
            else rx_state <= IDLE;
          end

          BIT0: if (bit_counter == 4'hf) begin rx_buffer[0] <= RXD; rx_state <= BIT1; end
          
          BIT1: if (bit_counter == 4'hf) begin rx_buffer[1] <= RXD; rx_state <= BIT2; end
          
          BIT2: if (bit_counter == 4'hf) begin rx_buffer[2] <= RXD; rx_state <= BIT3; end
          
          BIT3: if (bit_counter == 4'hf) begin rx_buffer[3] <= RXD; rx_state <= BIT4; end
          
          BIT4: if (bit_counter == 4'hf) begin 
            rx_buffer[4] <= RXD; 
            if (data_bits_expected == 4'd5) rx_state <= (LCR[3] ? PARITY : STOP1);
            else rx_state <= BIT5;
          end
          
          BIT5: if (bit_counter == 4'hf) begin
            rx_buffer[5] <= RXD;
            if (data_bits_expected == 4'd6) rx_state <= (LCR[3] ? PARITY : STOP1);
            else rx_state <= BIT6;
          end
          
          BIT6: if (bit_counter == 4'hf) begin
            rx_buffer[6] <= RXD;
            if (data_bits_expected == 4'd7) rx_state <= (LCR[3] ? PARITY : STOP1);
            else rx_state <= BIT7;
          end
          
          BIT7: if (bit_counter == 4'hf) begin
            rx_buffer[7] <= RXD;
            rx_state <= (LCR[3] ? PARITY : STOP1);
          end

          PARITY: if (bit_counter == 4'hf) begin
                    parity_bit <= RXD;
                    case (LCR[5:4])
                      2'b00: parity_error <= (RXD !== ~(^rx_buffer)); // odd parity generator
                      2'b01: parity_error <= (RXD !==  (^rx_buffer)); // even parity generator
                      2'b10: parity_error <= (RXD !== 1'b1);          // stick-1
                      2'b11: parity_error <= (RXD !== 1'b0);          // stick-0
                    endcase
                    rx_state <= STOP1;
                  end

          STOP1: if (bit_counter == 4'hf) begin
                   if (RXD != 1'b1) framing_error <= 1'b1;
                   if (LCR[2]) rx_state <= STOP2;
                   else begin
                     if (!rx_fifo_full) begin
                       if((RXD == 1'b1) && !parity_error && !break_error) begin
                         rx_buffer_temp <= rx_buffer;
                         push_rx_fifo   <= 1'b1;
                       end
                     end 
                     else rx_overrun <= 1'b1;
                     rx_state <= IDLE;
                   end
                 end

          STOP2: if (bit_counter == 4'hf) begin
                   if (RXD != 1'b1) framing_error <= 1'b1;
                   if (!rx_fifo_full) begin
                     if((RXD == 1'b1) && !parity_error && !break_error) begin
                         rx_buffer_temp <= rx_buffer;
                         push_rx_fifo   <= 1'b1;
                       end
                   end 
            	   else rx_overrun <= 1'b1;
                   rx_state <= IDLE;
                 end
        endcase
      end
    end
  end

  
  // Overrun
  always @(posedge PCLK) begin
    if (!PRESETn) rx_overrun <= 1'b0;
    else if (push_rx_fifo && rx_fifo_full) rx_overrun <= 1'b1;
  end

  // decode toc_value from LCR[3:0]
  always @(*) begin
    case (LCR[3:0])
      4'h0: toc_value = 10'd447;
      4'h1: toc_value = 10'd511;
      4'h2: toc_value = 10'd575;
      4'h3: toc_value = 10'd629;
      4'h4: toc_value = 10'd479;
      4'h5: toc_value = 10'd575;
      4'h6: toc_value = 10'd675;
      4'h7: toc_value = 10'd703;
      4'h8: toc_value = 10'd575;
      4'h9: toc_value = 10'd639;
      4'hA: toc_value = 10'd543;
      4'hB: toc_value = 10'd639;
      4'hC: toc_value = 10'd703;
      4'hD: toc_value = 10'd767;
      4'hE: toc_value = 10'd639;
      4'hF: toc_value = 10'd767;
      default: toc_value = 10'd511;
    endcase
  end
  assign brc_value = toc_value[9:2];  // upper bits become break counter preset

  // Break Counter (count_b)
  always @(posedge PCLK) begin
    if (!PRESETn) begin
      count_b     <= 8'd0;
      break_error <= 1'b0;
    end else begin
      if (!enable) begin
        count_b     <= brc_value;
        break_error <= 1'b0;
      end
      else if (RXD == 1'b0) begin
        // RX line low → decrement counter
        if (count_b != 8'd0)
          count_b <= count_b - 1'b1;
        // When counter reaches 0 → assert break_error
        break_error <= (count_b == 8'd1);
      end
      else begin
        // RX line high → reload counter, clear break
        count_b     <= brc_value;
        break_error <= 1'b0;
      end
    end
  end

  // Timeout Counter (count_t)
  always @(posedge PCLK) begin
    if (!PRESETn) begin
      count_t  <= 10'd0;
      time_out <= 1'b0;
    end else begin
      if (!enable) begin
        count_t  <= toc_value;
        time_out <= 1'b0;
      end
      else if (push_rx_fifo || pop_rx_fifo || (rx_fifo_count != 0)) begin
        // Any activity → reload
        count_t  <= toc_value;
        time_out <= 1'b0;
      end
      else if (count_t != 10'd0) begin
        count_t  <= count_t - 1'b1;
        time_out <= (count_t == 10'd1);
      end
//       else begin
//         time_out <= 1'b1;
//       end
    end
  end
endmodule 
