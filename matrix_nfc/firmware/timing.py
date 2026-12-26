"""Preserve microphone arithmetic and SAM3 transaction edges at 150 MHz."""
from pathlib import Path


def retime(core):
    # Channel remains stable from S_READ through S_STORE. Register the
    # selected sign concurrently with the accumulator read.
    cic = Path(core)/"rtl/wb_mic_array/cic.v"
    text = cic.read_bytes().decode("latin1")
    assert "case(pdm_data_reg[channel])" in text
    text = text.replace("always @(*) begin", """reg sign_q;
always @(posedge clk) sign_q <= pdm_data_reg[channel];
always @(*) begin""", 1).replace("case(pdm_data_reg[channel])", "case(sign_q)")
    cic.write_bytes(text.encode("latin1"))
    mic = Path(core)/"rtl/wb_mic_array/mic_array.v"
    v = mic.read_bytes().decode("latin1")
    v = v.replace("  mic_fir #(", """  // Keep the gain and saturation logic off the FIR block RAM input.
  reg [DATA_WIDTH-1:0] gained_q;
  reg [CHANNELS_WIDTH-1:0] channel_q;
  reg valid_q;
  always @(posedge clk) begin
    gained_q <= boundered_data;
    channel_q <= channel;
    valid_q <= write_memory && !resetn;
  end
  mic_fir #(""")
    a,b = v.index("  mic_fir #("), v.index("  reg [ADDR_WIDTH_BUFFER-1:0] wr_addr;")
    inst = v[a:b].replace("(write_memory ", "(valid_q ").replace("(channel ", "(channel_q ").replace("(boundered_data)", "(gained_q)")
    assert inst.count("valid_q") == 2 and "channel_q" in inst and "gained_q" in inst
    mic.write_bytes((v[:a]+inst+v[b:]).encode("latin1"))
    fir = Path(core)/"rtl/wb_mic_array/fir.v"
    v = fir.read_bytes().decode("latin1").replace("\r\n", "\n")
    assert v.count("assign factor_wire = data_reg_a * data_reg_b;") == 1
    v = v.replace("assign factor_wire = data_reg_a * data_reg_b;", """
  // Isolate block RAM delay from the DSP multiplier. Delay both control
  // strobes by the same one clock. No rate, product or rounding changes.
  wire signed [35:0] product;
  reg write_q, clear_q;
`ifdef __ICARUS__
  reg signed [FIR_TAP_WIDTH-1:0] tap_q;
  reg signed [DATA_WIDTH-1:0] sample_q;
  always @(posedge clk) begin
    tap_q <= data_reg_a;
    sample_q <= data_reg_b;
  end
  reg signed [35:0] sim_product;
  always @(posedge clk) sim_product <= tap_q * sample_q;
  assign product = sim_product;
`else
  // Force both operand and product registers into the same Spartan-6 DSP.
  DSP48A1 #(.A0REG(0),.B0REG(0),.A1REG(1),.B1REG(1),.MREG(1),
             .OPMODEREG(0),.RSTTYPE("SYNC")) pcm_mult (
    .CLK(clk), .A({{2{data_reg_a[15]}},data_reg_a}),
    .B({{2{data_reg_b[15]}},data_reg_b}), .M(product),
    .CEA(1'b1),.CEB(1'b1),.CEM(1'b1),.RSTA(resetn),.RSTB(resetn),.RSTM(resetn),
    .C(48'b0),.D(18'b0),.PCIN(48'b0),.CARRYIN(1'b0),.OPMODE(8'b1),
    .CEC(1'b0),.CED(1'b0),.CECARRYIN(1'b0),.CEOPMODE(1'b0),.CEP(1'b0),
    .RSTC(1'b0),.RSTD(1'b0),.RSTCARRYIN(1'b0),.RSTOPMODE(1'b0),.RSTP(1'b0)
  );
`endif
  always @(posedge clk or posedge resetn) begin
    if (resetn) begin
      write_q <= 0;
      clear_q <= 0;
    end else begin
      write_q <= write_data_p1;
      clear_q <= reset_tap_p1;
    end
  end
  assign factor_wire = product[31:0];""")
    v = v.replace("  reg signed [DATA_WIDTH-1:0] data_reg_c;", "  wire signed [DATA_WIDTH-1:0] data_reg_c = {product[31],product[29:15]};")
    v = "\n".join(line for line in v.split("\n") if not ("data_reg_c" in line and line.strip().startswith("data_reg_c") and "<=" in line))
    v = v.replace("write_data_p2 <= write_data_p1;", "write_data_p2 <= write_q;")
    v = v.replace("reset_tap_p2  <= reset_tap_p1;", "reset_tap_p2  <= clear_q;")
    assert "write_data_p2 <= write_q;" in v and "reset_tap_p2  <= clear_q;" in v
    fir.write_bytes(v.encode("latin1"))
    mcu = Path(core)/"rtl/wb_mcu_bram/wb_mcu_bram.v"
    v = mcu.read_bytes().decode("latin1").replace("\r\n", "\n")
    start, end = v.index("  reg mcu_we"), v.index("  wire [MCU_DATA_WIDTH-1:0] mcu_rdBus")
    v = v[:start] + """  // Sample the same input tuple at the same rising edge as upstream.
  // Its falling-edge FSM computed previous_idle && current_write.
  // Compute this from the captured tuple for the next BRAM rising edge.
  reg previous_idle = 0;
  wire idle_now = mcu_sncs | mcu_snwe;
  wire mcu_we = previous_idle && !idle_now;
  wire [MCU_DATA_WIDTH-1:0] mcu_wdBus = mcu_buffer_data;
""" + v[end:]
    start, end = v.index("/* write access cpu to bram */"), v.index("  RAMB16_S9_S18 ram")
    v = v[:start] + """  always @(posedge mcu_clk)
    previous_idle <= idle_now;

""" + v[end:]
    a,b = v.index("/* synchronize signals */"), v.index("/* bram interfaz signals */")
    v = v[:a] + v[a:b].replace("  reg ", '  (* IOB = "FALSE" *) reg ') + v[b:]
    mcu.write_bytes(v.encode("latin1"))


if __name__ == "__main__":
    import sys
    retime(sys.argv[1])
