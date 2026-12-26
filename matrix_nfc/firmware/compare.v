// Simulation only. Instantiates an unmodified upstream top (renamed stock_top)
// alongside the patched top under the exact same Pi traffic and PDM inputs.
`timescale 1ns/1ps
module compare;
    tb demo();
    wire ref_pdm, ref_irq, ref_led;
    stock_top gold(.clk_50(1'b0),.resetn(demo.reset),.mosi(demo.tx),
        .ss(demo.cs),.ss1(demo.ce1),.sck(demo.ck),.nfc_miso(demo.rx_nfc),
        .nfc_irq(demo.irq),.pdm_data(demo.pdm),.pdm_clk(ref_pdm),
        .mic_irq(ref_irq),.everloop_ctl(ref_led),
        .mcu_nwe(demo.mwe),.mcu_ncs(demo.mcs),.mcu_nrd(1'b1),.mcu_addr(demo.maddr),.mcu_sram_data(demo.mdata),
        .ir_tx_pi(1'b0),.ir_rx(1'b1),.uart_rx_pi(1'b1),.zigbee_rx(1'b1),
        .zwave_rxd(1'b1),.zwave_cs(1'b1),.zwave_miso(1'b0),
        .i2c_sda(1'b1),.i2c_scl(1'b1),.nrst_deprecated(1'b0));
    integer j, count=0, mcu_writes=0;
    initial begin
        gold.mcu_bram0.mcu_w_st=0;
        gold.mcu_bram0.mcu_we=0;
    end
    always @(posedge gold.nclk) if ($time>600) begin
        if (gold.mcu_bram0.mcu_we !== demo.dut.mcu_bram0.mcu_we)
            $fatal(1,"SAM write edge mismatch");
        if (gold.mcu_bram0.mcu_we) begin
            if ({gold.mcu_bram0.mcu_wdBus,gold.mcu_bram0.mcu_buffer_addr} !==
                {demo.dut.mcu_bram0.mcu_wdBus,demo.dut.mcu_bram0.mcu_buffer_addr})
                $fatal(1,"SAM write word mismatch");
            mcu_writes=mcu_writes+1;
        end
    end
    reg delayed_we, delayed_irq, first_we, first_irq;
    reg [15:0] delayed_sample, delayed_addr, first_sample, first_addr;
    always @(posedge gold.clk) begin
        first_we <= gold.mic_array0.mic_array0.write_data;
        first_irq <= ref_irq;
        first_sample <= gold.mic_array0.mic_array0.data_out_p;
        first_addr <= gold.mic_array0.mic_array0.wr_addr;
        delayed_we <= first_we;
        delayed_irq <= first_irq;
        delayed_sample <= first_sample;
        delayed_addr <= first_addr;
    end
    reg [7:0] nonzero=0, seen=0;
    // Synthetic FIR and zero-filled history instead of unknown simulation RAM.
    // Neither modification is in the synthesizable design.
    initial begin
        for(j=0;j<1024;j=j+1) begin
            gold.mic_array0.mic_array0.mic_fir0.mic_fir_data0.ram[j]=0;
            demo.dut.mic_array0.mic_array0.mic_fir0.mic_fir_data0.ram[j]=0;
        end
        for(j=0;j<128;j=j+1) begin
            gold.mic_array0.mic_fir_coeff0.ram[j]=16'h2010;
            demo.dut.mic_array0.mic_fir_coeff0.ram[j]=16'h2010;
        end
        wait(demo.frames==18);
        $display("Compared %0d PCM writes, channels seen %h, nonzero %h",count,seen,nonzero);
        $display("SAM writes %0d",mcu_writes);
        if(mcu_writes!=128) $fatal(1,"missing MCU writes");
        if(count<16 || seen!==255 || nonzero!==255) $fatal(1,"inconclusive audio test");
    end
    wire [15:0] sample = demo.dut.mic_array0.mic_array0.data_out_p;
    wire [2:0] channel = demo.dut.mic_array0.mic_array0.wr_addr[2:0];
    always @(posedge gold.clk) if (!demo.reset && $time>600) begin
        if ({ref_pdm,delayed_irq,ref_led} !== {demo.pdm_clk,demo.mic_irq,demo.leds})
            $fatal(1,"PDM, IRQ or Everloop mismatch");
        if (delayed_we !== demo.dut.mic_array0.mic_array0.write_data)
            $fatal(1,"PCM write timing changed");
        if (delayed_we) begin
            if (delayed_addr !== demo.dut.mic_array0.mic_array0.wr_addr ||
                delayed_sample !== sample || ^sample===1'bx)
                $fatal(1,"PCM mismatch or unknown sample %h",sample);
            count=count+1;
            seen[channel]=1;
            if(sample!=0) nonzero[channel]=1;
        end
    end
endmodule
