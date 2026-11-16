// compact AES-128 encrypt-only, byte-serial
// one shared s-box (rom design from secworks/aes, BSD-2, original work NIST's FIPS197), on-the-fly key schedule
// ~10*(16+4+1)+1 = 211 cycles/block
`default_nettype none
module aes128_enc(
    input  wire         clk,
    input  wire         start,          // 1-cycle pulse while idle
    input  wire [127:0] key,
    input  wire [127:0] pt,
    output wire [127:0] ct,             // valid when done pulses, held until next start
    output reg          done
);

  localparam IDLE=2'd0, SUB=2'd1, KSUB=2'd2, MIX=2'd3;
  reg [1:0]   st = IDLE;
  reg [127:0] s = 0, k = 0;
  reg [31:0]  c = 0, t = 0;
  reg [7:0]   rc = 0;
  reg [3:0]   rnd = 0;
  reg [4:0]   cnt = 0;
  assign ct = s;

  wire [7:0]  sb_in = (st == SUB) ? s[127:120] : c[31:24];
  wire [31:0] sbo;
  aes_sbox sbox(
    .sboxw({24'h0, sb_in}), 
    .new_sboxw(sbo)
  );   // other 3 lanes pruned

  function [7:0] xt(input [7:0] x); xt = {x[6:0],1'b0} ^ (x[7] ? 8'h1b : 8'h00); endfunction

  // ShiftRows (state is column-major, byte0 = MSB): new[4c+r] = old[4*((c+r)%4)+r]
  wire [127:0] sr, mc;
  genvar gc, gr;
  generate
    for (gc = 0; gc < 4; gc = gc + 1) begin : col
      for (gr = 0; gr < 4; gr = gr + 1) begin : row
        localparam SRC = 4*((gc+gr)%4) + gr;
        assign sr[127-8*(4*gc+gr) -: 8] = s[127-8*SRC -: 8];
      end
      wire [7:0] a0 = sr[127-32*gc -: 8], a1 = sr[119-32*gc -: 8], a2 = sr[111-32*gc -: 8], a3 = sr[103-32*gc -: 8];
      assign mc[127-32*gc -: 32] = {
        xt(a0) ^ xt(a1) ^ a1 ^ a2 ^ a3,
        a0 ^ xt(a1) ^ xt(a2) ^ a2 ^ a3,
        a0 ^ a1 ^ xt(a2) ^ xt(a3) ^ a3,
        xt(a0) ^ a0 ^ a1 ^ a2 ^ xt(a3) 
      };
    end
  endgenerate

  wire [31:0] nw0 = k[127:96] ^ t ^ {rc, 24'h0};
  wire [31:0] nw1 = k[95:64]  ^ nw0;
  wire [31:0] nw2 = k[63:32]  ^ nw1;
  wire [31:0] nw3 = k[31:0]   ^ nw2;
  wire [127:0] nk = {nw0, nw1, nw2, nw3};

  always @(posedge clk) begin
    done <= 1'b0;
    case (st)
      IDLE: if (start) begin
              s <= pt ^ key; 
              k <= key; 
              rc <= 8'h01; 
              rnd <= 4'd1; 
              cnt <= 0;
              c <= {key[23:0], key[31:24]};          // RotWord(w3)
              st <= SUB;
            end
      SUB:  begin                                     // rotate state through the S-box
              s <= {s[119:0], sbo[7:0]};
              cnt <= cnt + 1'b1;
              if (cnt == 15) begin 
                cnt <= 0; 
                st <= KSUB; 
              end
            end
      KSUB: begin                                     // SubWord(RotWord(w3)) -> t
              t <= {t[23:0], sbo[7:0]};
              c <= {c[23:0], 8'h00};
              cnt <= cnt + 1'b1;
              if (cnt == 3) begin 
                cnt <= 0; 
                st <= MIX; 
              end
            end
      MIX:  begin
              s  <= ((rnd == 4'd10) ? sr : mc) ^ nk;
              k  <= nk;
              rc <= xt(rc);
              c  <= {nw3[23:0], nw3[31:24]};
              if (rnd == 4'd10) begin 
                st <= IDLE; 
                done <= 1'b1; 
              end
              else begin 
                rnd <= rnd + 1'b1; 
                st <= SUB; 
              end
            end
    endcase
  end
endmodule
