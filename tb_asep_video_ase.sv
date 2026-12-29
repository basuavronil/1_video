// Compile with: 0_common/*.sv 1_video/*.sv
// Icarus: iverilog -g2012 -s tb_asep_video_ase -o sim 0_common/*.sv 1_video/*.sv 1_video/tb/tb_asep_video_ase.sv && vvp sim
`timescale 1ns/1ps
// Tables 7-8 .. 7-13
module tb_asep_video_ase;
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

  reg cv = 0, fol = 0; wire cr; reg [1:0] tsm = 0; reg [31:0] tsv = 0; wire mv, mr, ml, le; wire [31:0] md; wire [2:0] mc;
  wire pv, pr, pl, pe; wire [31:0] pd; wire [2:0] pc; integer nle = 0;
  tb_src src (clk, pv, pr, pd, pc, pl, pe);
  tb_sink #(.NAME("packet")) snk (clk, mv, mr, md, mc, ml, 1'b0);
  always @(posedge clk) if (rst_n && le) nle = nle + 1;
  task go;                                       // issue the command, then compare with pk[]
    integer q; begin
      for (q = 0; q < pn; q = q + 1) snk.ex(pk[q]); snk.ex_end(0);
      cv <= 1; @(posedge clk); while (!cr) @(posedge clk); cv <= 0; #1;
    end
  endtask
  task rh(input [6:0] st); begin fol = $urandom; tsm = $urandom; tsv = $urandom; hdr(st, fol, tsm, tsv); end endtask
  task drain; begin while (snk.left(0) > 0) tick(1); tick(5); end endtask
  reg [2:0] ty; reg vs, ve; reg [3:0] str, pf, pdp; reg [13:0] vl, ppl; reg [1:0] pa; reg [7:0] fr, hbp, hs; reg [15:0] ln; reg [6:0] hfp; reg hp;
  asep_video_ase dut (.clk(clk), .rst_n(rst_n), .c_valid(cv), .c_ready(cr), .c_follow(fol), .c_ts_mode(tsm), .c_ts(tsv), .c_htype(ty), .c_vsync(vs), .c_vend(ve), .c_vstream(str), .c_vlength(vl),
    .c_pfmt(pf), .c_pdepth(pdp), .c_palpha(pa), .c_frame_rate(fr), .c_lines(ln), .c_ppl(ppl), .c_hbp(hbp), .c_hsync(hs), .c_hfp(hfp), .c_hpol(hp),
    .p_valid(pv), .p_ready(pr), .p_data(pd), .p_cnt(pc), .p_last(pl), .m_valid(mv), .m_ready(mr), .m_data(md), .m_cnt(mc), .m_last(ml), .len_err(le));
  integer k, i, n, m; reg [7:0] v;
  initial begin
    reset;
    for (k = 0; k < 200; k = k + 1) begin
      rh(7'h01); ty = k % 5; {vs, ve, str, pf, pdp, pa, fr, hbp, hs, hfp, hp} = {$urandom, $urandom}; ln = $urandom; ppl = $urandom;
      vl = 1 + $urandom % 60; pf = 0; pdp = 4'd2; n = 0;                        // RAW12: 2*vl pixels * 12 bit = 3*vl bytes
      if (k % 10 == 1) begin pf = 4'd1; pdp = 4'd0; end                          // RGB888: 6*vl bytes
      b({ty, 5'd0});
      if (ty == 0) begin b(fr); b2(ln); b({2'b00, ppl[13:8]}); b(ppl[7:0]); b(hbp); b(hs); b({hfp, hp}); crc_from(0); end
      else begin
        pk[pn-1] = {ty, vs, ve, 1'b0, str[3:2]}; b({str[1:0], vl[13:8]}); b(vl[7:0]); b({pf, pdp}); b({pa, 6'd0}); crc_from(0); m = pn;
        n = (ty == 1) ? (pf == 1 ? 6*vl : 3*vl) : (ty == 4) ? 0 : vl;
        for (i = 0; i < n; i = i + 1) begin v = $urandom; b(v); src.put(v); end if (n > 0) src.fin(0);
        crc_from(m);
      end
      go;
    end
    drain; ck("length errors", nle, 0); finish_tb(snk.errors);
  end
endmodule
