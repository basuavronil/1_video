// asep_video_ase (7.4) : Video Data encapsulator - video line and Pixelclk packets.
// Pixel bytes arrive already packed (Table II-1 is outside the supplied chapter).
module asep_video_ase (
  input  wire        clk, rst_n,
  input  wire        c_valid,
  output wire        c_ready,
  input  wire        c_follow,
  input  wire [1:0]  c_ts_mode,
  input  wire [31:0] c_ts,
  input  wire [2:0]  c_htype,                  // 0 Pixelclk, 1 video, 2 format, 3 user, 4 null
  // video line fields (Table 7-9)
  input  wire        c_vsync, c_vend,
  input  wire [3:0]  c_vstream,
  input  wire [13:0] c_vlength,                // types 1,4: pixels/2; types 2,3: bytes
  input  wire [3:0]  c_pfmt, c_pdepth,
  input  wire [1:0]  c_palpha,
  // Pixelclk fields (Table 7-12)
  input  wire [7:0]  c_frame_rate,
  input  wire [15:0] c_lines,
  input  wire [13:0] c_ppl,
  input  wire [7:0]  c_hbp, c_hsync,
  input  wire [6:0]  c_hfp,
  input  wire        c_hpol,
  // line payload
  input  wire        p_valid,
  output wire        p_ready,
  input  wire [31:0] p_data,
  input  wire [2:0]  p_cnt,
  input  wire        p_last,
  output wire        m_valid,
  input  wire        m_ready,
  output wire [31:0] m_data,
  output wire [2:0]  m_cnt,
  output wire        m_last,
  output wire        len_err
);
  wire is_clk = (c_htype == 3'd0);
  wire [127:0] th = is_clk
    ? {8'h00, c_frame_rate, c_lines, 2'b00, c_ppl, c_hbp, c_hsync, c_hfp, c_hpol, 56'h0}
    : {c_htype, c_vsync, c_vend, 1'b0, c_vstream, c_vlength, c_pfmt, c_pdepth, c_palpha, 6'd0, 88'h0};
  wire known, hcrc, nocrc, tail2; wire [4:0] tlen; wire [20:0] plen;
  assign {known, hcrc, nocrc, tail2, tlen, plen} = asep_pkg::layout(asep_pkg::ST_VIDEO, th);
  asep_pkt_tx u_tx (.clk(clk), .rst_n(rst_n), .d_valid(c_valid), .d_ready(c_ready),
    .d_stype(asep_pkg::ST_VIDEO), .d_follow(c_follow), .d_ts_mode(c_ts_mode), .d_ts(c_ts),
    .d_thdr(th), .d_tlen(tlen), .d_hcrc(hcrc), .d_nocrc(nocrc), .d_has_pay(plen != 21'd0),
    .d_plen(plen), .d_plen_chk(known), .d_tail_en(tail2), .d_tail(16'h0),
    .p_valid(p_valid), .p_ready(p_ready), .p_data(p_data), .p_cnt(p_cnt), .p_last(p_last),
    .m_valid(m_valid), .m_ready(m_ready), .m_data(m_data), .m_cnt(m_cnt), .m_last(m_last), .len_err(len_err));
endmodule
