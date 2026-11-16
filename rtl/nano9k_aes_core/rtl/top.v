`default_nettype none
// AES-128 ECB encrypt engine behind the BL702 USB-UART
// protocol (115200 8N1):
//   'K' + 16 bytes  -> load AES-128 key (kept in a register), reply 'K'
//   'E' + 16 bytes  -> encrypt one block (ECB), reply 16 ciphertext bytes
// boot self-test (FIPS-197 C.1) runs once; led_n[0]=pass, led_n[1]=fail.
module top #(
  parameter CLKDIV = 234
)(
    input  wire       clk,       // 27 MHz
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire [5:0] led_n
);

  // ---- power-on reset (async-low into the AES core) ----
  reg [7:0] por = 8'h00;
  reg       reset_n = 1'b0;
  always @(posedge clk) begin
    if (!(&por)) por <= por + 1'b1;
    reset_n <= &por;
  end

  // ---- uart ----
  wire [7:0] rx_d; wire rx_v;
  reg  [7:0] tx_d; reg tx_go; wire tx_busy;

  uart_rx #(
    CLKDIV
  ) u_rx(
    .clk(clk), 
    .rx(uart_rx), 
    .data(rx_d), 
    .valid(rx_v)
  );

  uart_tx #(
    CLKDIV
  ) u_tx(
    .clk(clk), 
    .data(tx_d), 
    .start(tx_go), 
    .tx(uart_tx), 
    .busy(tx_busy)
  );

  // ---- aes ----
  reg  [127:0] key_r = 0, blk_r = 0;
  reg          start_p = 0;
  wire         done;
  wire [127:0] result;

  aes128_enc core(
  .clk(clk), 
  .start(start_p), 
  .key(key_r), 
  .pt(blk_r), 
  .ct(result), 
  .done(done)
  );

  localparam [127:0] ST_KEY = 128'h000102030405060708090a0b0c0d0e0f;
  localparam [127:0] ST_PT  = 128'h00112233445566778899aabbccddeeff;
  localparam [127:0] ST_CT  = 128'h69c4e0d86a7b0430d8cdb78070b4c55a;

  localparam S_BOOT=0, S_IDLE=1, S_RXK=2, S_RXE=3,
             S_NEXT=6, S_NEXTW=7, S_TX=8, S_TXW=9, S_ACK=10;
  reg [3:0] st = S_BOOT;
  reg [4:0] n = 0;
  reg       selftest = 1, pass = 0, fail = 0;
  reg [127:0] txsh;

  always @(posedge clk) begin
    start_p <= 0; 
    tx_go <= 0;
    if (!reset_n) begin
      st <= S_BOOT; 
      selftest <= 1; 
      pass <= 0; 
      fail <= 0;
    end else case (st)
      S_BOOT: begin 
        key_r <= ST_KEY; 
        blk_r <= ST_PT; 
        st <= S_NEXT; 
      end
      S_IDLE: if (rx_v) begin
                n <= 0;
                if (rx_d == "K") st <= S_RXK;
                else if (rx_d == "E") st <= S_RXE;
              end
      S_RXK:  if (rx_v) begin
                key_r <= {key_r[119:0], rx_d};
                n <= n + 1; 
                if (n == 15) begin 
                  tx_d <= "K"; 
                  tx_go <= 1; 
                  st <= S_ACK; 
                end
              end
      S_RXE:  if (rx_v) begin
                blk_r <= {blk_r[119:0], rx_d};
                n <= n + 1; 
                if (n == 15) st <= S_NEXT;
              end
      S_NEXT:  begin 
        start_p <= 1; 
        st <= S_NEXTW; 
      end
      S_NEXTW: if (done) begin
                 if (selftest) begin
                   selftest <= 0; 
                   pass <= (result == ST_CT); 
                   fail <= (result != ST_CT);
                   st <= S_IDLE;
                 end else begin 
                  txsh <= result; 
                  n <= 0; 
                  st <= S_TX; 
                  end
               end
      S_TX:   if (!tx_busy && !tx_go) begin
                tx_d <= txsh[127:120]; 
                txsh <= {txsh[119:0], 8'h00}; 
                tx_go <= 1;
                n <= n + 1; 
                st <= S_TXW;
              end
      S_TXW:  st <= (n == 16) ? S_IDLE : S_TX;            // 1 cycle lets tx_busy rise
      S_ACK:  st <= S_IDLE;
      default: st <= S_IDLE;
    endcase
  end

  reg [24:0] hb = 0; 
  always @(posedge clk) hb <= hb + 1'b1;
  assign led_n = ~{hb[24], 1'b0, st != S_IDLE && st != S_BOOT, 1'b0, fail, pass};
endmodule
