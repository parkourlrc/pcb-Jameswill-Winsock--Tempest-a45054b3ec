`default_nettype none
// 8N1, CLKDIV = clk_hz / baud (27_000_000/115200 = 234.4 -> 234, 0.16% error)
module uart_rx #(
  parameter CLKDIV = 234
)(
    input wire clk, 
    input wire rx,
    output reg [7:0] data, 
    output reg valid
);
  reg [1:0] sync = 2'b11;
  reg [15:0] cnt = 0;
  reg [3:0] bitn = 0;
  reg busy = 0;
  reg [7:0] sh = 0;

  always @(posedge clk) begin
    sync <= {sync[0], rx};
    valid <= 1'b0;
    if (!busy) begin
      if (!sync[1]) begin            // start edge
        busy <= 1; 
        cnt <= CLKDIV/2; 
        bitn <= 0;   // sample mid start bit
      end
    end else if (cnt == 0) begin
      cnt <= CLKDIV-1;
      if (bitn == 0) begin
        if (sync[1]) begin 
          busy <= 0; // glitch, not a real start bit
        end    
        bitn <= 1;
      end else if (bitn <= 8) begin
        sh <= {sync[1], sh[7:1]}; 
        bitn <= bitn + 1;
      end else begin                 // stop bit
        busy <= 0;
        if (sync[1]) begin 
          data <= sh; 
          valid <= 1; 
        end
      end
    end else cnt <= cnt - 1;
  end
endmodule

module uart_tx #(
  parameter CLKDIV = 234
)(
    input wire clk, 
    input wire [7:0] data, 
    input wire start,
    output reg tx, 
    output wire busy
);
  reg [15:0] cnt = 0;
  reg [3:0] bitn = 0;
  reg [9:0] sh = 10'h3ff;
  reg act = 0;
  initial tx = 1;
  assign busy = act;
  always @(posedge clk) begin
    if (!act) begin
      if (start) begin 
        sh <= {1'b1, data, 1'b0}; 
        act <= 1; 
        cnt <= CLKDIV-1; 
        bitn <= 0; 
        tx <= 0; end
    end else if (cnt == 0) begin
      cnt <= CLKDIV-1;
      if (bitn == 9) begin 
        act <= 0; 
        tx <= 1; 
      end
      else begin 
        sh <= {1'b1, sh[9:1]}; 
        tx <= sh[1]; 
        bitn <= bitn + 1; 
      end
    end else begin 
      cnt <= cnt - 1; 
    end
  end
endmodule
