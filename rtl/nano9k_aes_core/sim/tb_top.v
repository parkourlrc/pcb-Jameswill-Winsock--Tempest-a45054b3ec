`timescale 1ns/1ps
module tb_top;
  localparam DIV = 8;
  reg clk = 0; 
  always #5 clk = ~clk;
  reg rx = 1; 
  wire tx; 
  wire [5:0] led_n;

  top #(DIV) dut(
    .clk(clk), 
    .uart_rx(rx), 
    .uart_tx(tx), 
    .led_n(led_n)
  );

  task send(input [7:0] b); integer i; begin
    rx = 0; 
    repeat (DIV) @(posedge clk);

    for (i=0;i<8;i=i+1) begin 
      rx = b[i]; 
      repeat (DIV) @(posedge clk); 
    end

    rx = 1; 
    repeat (DIV) @(posedge clk);
  end endtask

  task recv(output [7:0] b); integer i; begin
    @(negedge tx); 
    repeat (DIV + DIV/2) @(posedge clk);

    for (i=0;i<8;i=i+1) begin 
      b[i] = tx; 
      repeat (DIV) @(posedge clk); 
    end
  end endtask

  reg [127:0] key, pt, ct, got; 
  reg [7:0] b; 
  integer i, errs = 0;

  task run(input [127:0] k, input [127:0] p, input [127:0] expect_ct); begin
    send("K"); 
    for (i=15;i>=0;i=i-1) send(k[i*8 +: 8]);

    recv(b); 
    if (b !== "K") begin 
      $display("no ack: %h", b); 
      errs = errs+1; 
    end

    send("E"); 
    for (i=15;i>=0;i=i-1) send(p[i*8 +: 8]);

    for (i=15;i>=0;i=i-1) begin 
      recv(b); 
      got[i*8 +: 8] = b; 
    end

    $display("ct=%h exp=%h %s", got, expect_ct, got===expect_ct ? "OK":"FAIL");
    if (got !== expect_ct) errs = errs+1;
  end endtask

  initial begin
    repeat (4000) @(posedge clk);
    $display("selftest led_n[1:0]=%b (want 10: pass LED lit, fail off)", led_n[1:0]);
    if (led_n[1:0] !== 2'b10) begin 
      errs = errs+1; 
      $display("SELFTEST BAD"); 
    end

    run(128'h000102030405060708090a0b0c0d0e0f, 128'h00112233445566778899aabbccddeeff, 128'h69c4e0d86a7b0430d8cdb78070b4c55a);
    run(128'h2b7e151628aed2a6abf7158809cf4f3c, 128'h3243f6a8885a308d313198a2e0370734, 128'h3925841d02dc09fbdc118597196a0b32);

    // same key, no re-K: block twice in a row (on-the-fly schedule must re-arm each block)
    for (i=0;i<2;i=i+1) begin : again
      integer j; 
      reg [127:0] g;

      send("E"); 
      for (j=15;j>=0;j=j-1) send(128'h3243f6a8885a308d313198a2e0370734 >> (j*8));

      for (j=15;j>=0;j=j-1) begin 
        recv(b); 
        g[j*8 +: 8] = b; 
      end

      $display("rekeyless ct=%h %s", g, g===128'h3925841d02dc09fbdc118597196a0b32 ? "OK":"FAIL");
      if (g !== 128'h3925841d02dc09fbdc118597196a0b32) errs = errs+1;
    end
    $display(errs==0 ? "ALL PASS" : "ERRORS=%0d", errs); 
    $finish;
  end
  initial begin 
    #50000000; 
    $display("TIMEOUT"); 
    $finish; 
  end

endmodule
