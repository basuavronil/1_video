// Compile with: 0_common/*.sv 1_video/*.sv
// Icarus: iverilog -g2012 -s tb_asep_video_asd -o sim 0_common/*.sv 1_video/*.sv 1_video/tb/tb_asep_video_asd.sv && vvp sim
`timescale 1ns/1ps
module tb_asep_video_asd;
// ---- clock, checks and reference packet builder (same text in every testbench)
reg clk = 0, rst_n = 0;
integer errors = 0, checks = 0;
always #5 clk = ~clk;
initial begin #(20_000_000); $display("FAIL: timeout"); $fatal; end

task tick(input integer n); repeat (n) @(posedge clk); endtask
task reset; begin rst_n = 0; tick(4); rst_n <= 1; tick(2); end endtask
task ck(input [255:0] name, input [159:0] got, input [159:0] exp);
  begin
    checks = checks + 1;
    if (got !== exp) begin errors = errors + 1; $display("%0t MISMATCH %0s: got %0h expected %0h", $time, name, got, exp); end
  end
endtask
task finish_tb(input integer extra);
  begin
    errors = errors + extra;
    if (errors == 0) $display("PASS");
    else             $display("FAIL errors=%0d", errors);
    $finish;
  end
endtask

// ---- reference packet: pk[0..pn-1]
reg [7:0] pk [0:131071]; integer pn = 0; integer mhb = 1;
// IEEE 802.3 CRC32, right-shifting form
function [31:0] ref_crc(input integer from, input integer to);
  reg [31:0] c; integer i, k;
  begin
    c = 32'hFFFFFFFF;
    for (i = from; i <= to; i = i + 1) begin
      c = c ^ {24'h0, pk[i]};
      for (k = 0; k < 8; k = k + 1) c = c[0] ? (c >> 1) ^ 32'hEDB88320 : (c >> 1);
    end
    ref_crc = ~c;
  end
endfunction
task b(input [7:0] v);   begin pk[pn] = v; pn = pn + 1; end endtask
task b2(input [15:0] v); begin b(v[15:8]); b(v[7:0]); end endtask
task b3(input [23:0] v); begin b(v[23:16]); b2(v[15:0]); end endtask
task b4(input [31:0] v); begin b2(v[31:16]); b2(v[15:0]); end endtask
task crc_from(input integer from); reg [31:0] c; begin c = ref_crc(from, pn - 1); b4(c); end endtask
task hdr(input [6:0] st, input fol, input [1:0] tsm, input [31:0] tsv);   // Tables 7-4 .. 7-7
  begin
    pn = 0; b({st, fol}); b({6'd0, tsm}); mhb = 1;
    if (tsm != 0) begin b4(tsv); mhb = 5; end
  end
endtask

  wire sv, sr, sl, se, hv, dn, ok, xc, xl, xt, xa, fo; wire [31:0] sd, tsq; wire [2:0] sc; wire [1:0] tsmq;
  wire pv, pr, pl; wire [31:0] pd; wire [2:0] pc; reg fol; reg [1:0] tsm; reg [31:0] tsv;
  tb_src src (clk, sv, sr, sd, sc, sl, se);
  integer nd = 0; reg [4:0] st; always @(posedge clk) if (dn) begin nd = nd + 1; st = {ok, xc, xl, xt, xa}; end
  task rh(input [6:0] s); begin fol = $urandom; tsm = $urandom; tsv = $urandom; hdr(s, fol, tsm, tsv); end endtask
  task go(input [4:0] exp);                      // send pk[], wait for done, check {ok,crc,len,type,abort}
    integer q, n0; begin
      n0 = nd; for (q = 0; q < pn; q = q + 1) src.put(pk[q]); src.fin(0);
      while (nd == n0) tick(1); #1; ck("status", st, exp);
      if (exp[4]) ck("common header", {fo, tsmq, tsq}, {fol, tsm, tsm == 0 ? 32'h0 : tsv});
    end
  endtask
  tb_sink #(.NAME("payload")) snk (clk, pv, pr, pd, pc, pl, 1'b0);
  wire [2:0] ty; wire vs, ve, hp; wire [3:0] str, pf, pdp; wire [13:0] vl, ppl; wire [1:0] pa; wire [7:0] fr, hbp, hs; wire [15:0] ln; wire [6:0] hfp;
  asep_video_asd dut (.clk(clk), .rst_n(rst_n), .s_valid(sv), .s_ready(sr), .s_data(sd), .s_cnt(sc), .s_last(sl), .s_err(se), .h_valid(hv), .done(dn), .ok(ok),
    .e_crc(xc), .e_len(xl), .e_type(xt), .e_abort(xa), .follow(fo), .ts_mode(tsmq), .ts(tsq), .htype(ty), .vsync(vs), .vend(ve), .vstream(str), .vlength(vl), .pfmt(pf), .pdepth(pdp), .palpha(pa),
    .frame_rate(fr), .lines(ln), .ppl(ppl), .hbp(hbp), .hsync(hs), .hfp(hfp), .hpol(hp), .p_valid(pv), .p_ready(pr), .p_data(pd), .p_cnt(pc), .p_last(pl));
  integer k, i, n, m, bad; reg [7:0] v, h1, h2, h4, h5; reg [63:0] r; integer hvs = 0; always @(posedge clk) if (hv) hvs = hvs + 1;
  initial begin
    reset;
    for (k = 0; k < 150; k = k + 1) begin
      rh(7'h01); hvs = 0; r = {$urandom, $urandom};
      if (k % 3 == 0) begin
        b(8'h00); r[45:44] = 0; for (i = 7; i >= 0; i = i - 1) b(r[8*i +: 8]); // rate, lines, 2'b0+ppl, hbp, hsync, hfp+pol
        r = {pk[pn-8], pk[pn-7], pk[pn-6], pk[pn-5], pk[pn-4], pk[pn-3], pk[pn-2], pk[pn-1]}; crc_from(0); go(5'b10000);
        ck("pixelclk fields", {ty, fr, ln, ppl, hbp, hs, hfp, hp}, {3'd0, r[63:40], r[37:0]});
      end else begin
        n = 1 + $urandom % 50; h1 = {3'd3, r[1:0], 1'b0, r[3:2]}; h2 = {r[5:4], 6'd0}; h4 = r[15:8]; h5 = {r[17:16], 6'd0};
        b(h1); b(h2); b(n); b(h4); b(h5); crc_from(0); m = pn; bad = (k % 3 == 2) ? 1 + k % 2 : 0;
        for (i = 0; i < n; i = i + 1) begin v = $urandom; b(v); end crc_from(m);
        if (bad == 1) pk[3] = pk[3] ^ 8'h80;                                    // header damaged
        else begin if (bad == 2) pk[m] = pk[m] ^ 8'h01; for (i = 0; i < n; i = i + 1) snk.ex(pk[m+i]); snk.ex_end(0); end
        go(bad == 0 ? 5'b10000 : 5'b01000); ck("header strobe", hvs, bad != 1);
        if (bad != 1) ck("line fields", {ty, vs, ve, str, vl, pf, pdp, pa}, {3'd3, r[1:0], r[3:2], r[5:4], 14'd0 | n[13:0], h4, r[17:16]});
      end
    end
    ck("payload left", snk.left(0), 0); finish_tb(snk.errors);
  end
endmodule
