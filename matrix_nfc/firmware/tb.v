`timescale 1ns/1ps
// Simulation only. Replace the DCM with the configured 150 MHz core clock.
module glbl;
    wire GSR = 0;
    wire GTS = 0;
endmodule
module creator_dcm #(parameter CLKFX_DIVIDE=1, CLKFX_MULTIPLY=3)
(input clkin, output reg clk_out_200, output nclk_out_200, output clk_out_25);
    initial clk_out_200 = 0;
    always #3.333 clk_out_200 = ~clk_out_200;
    assign nclk_out_200 = ~clk_out_200;
    assign clk_out_25 = 0;
endmodule
module tb;
    reg reset=0, cs=1, ck=1, tx=0, ce1=0, rx_nfc=0, irq=0;
    wire rx, nss, sck, mosi, power, irq_pi, mic_irq, pdm_clk, leds;
    reg [7:0] pdm=8'h55;
    reg mwe=1, mcs=1;
    reg [10:0] maddr=0;
    reg [7:0] mbyte=0;
    wire [7:0] mdata=mbyte;
    integer n;
    initial begin
        #1000;
        for(n=0;n<128;n=n+1) begin
            #57; maddr=11'h300+n; mbyte=n^8'h5a;
            #13; mcs=0; #24; mwe=0; #63; mwe=1; #29; mcs=1;
        end
    end
    integer frames=0, edges=0, pdm_edges=0;
    reg [15:0] nfc_tx=0;
    reg [15:0] expected=16'hee00;
    reg [7:0] reply=8'h82;
    system dut(.clk_50(1'b0),.resetn(reset),.mosi(tx),.miso(rx),.ss(cs),.ss1(ce1),.sck(ck),
        .nfc_miso(rx_nfc),.nfc_mosi(mosi),.nfc_cs(nss),.nfc_sck(sck),
        .nfc_rst(power),.nfc_irq(irq),.nfc_irq_pi(irq_pi),
        .pdm_data(pdm),.pdm_clk(pdm_clk),.mic_irq(mic_irq),.everloop_ctl(leds),
        .mcu_nwe(mwe),.mcu_ncs(mcs),.mcu_nrd(1'b1),.mcu_addr(maddr),.mcu_sram_data(mdata),
        .ir_tx_pi(1'b0),.ir_rx(1'b1),.uart_rx_pi(1'b1),.zigbee_rx(1'b1),
        .zwave_rxd(1'b1),.zwave_cs(1'b1),.zwave_miso(1'b0),
        .i2c_sda(1'b1),.i2c_scl(1'b1),.nrst_deprecated(1'b0));
    always @(posedge pdm_clk) begin pdm_edges=pdm_edges+1; pdm <= {pdm[6:0],~pdm[7]}; end
    time last_high, last_edge;
    always @(negedge nss) if (!reset) begin
        if (!power || sck || $time-last_high<100) $fatal(1,"invalid select");
        edges=0; last_edge=$time; nfc_tx=0;
    end
    always @(posedge sck) if (!reset) begin
        if (!power || nss || $time-last_edge<100) $fatal(1,"bad clock");
        last_edge=$time; nfc_tx={nfc_tx[14:0],mosi}; edges=edges+1;
    end
    always @(negedge sck) if (!reset && !nss) begin
        if ($time-last_edge<100) $fatal(1,"short high");
        last_edge=$time;
        if (edges>=8 && edges<16) rx_nfc<=reply[15-edges];
        else rx_nfc<=0;
    end
    always @(posedge nss) begin
        last_high=$time;
        if (!reset && $time>200) begin
            if (edges!=16 || nfc_tx!==expected) $fatal(1,"bad frame %h, %d clocks",nfc_tx,edges);
            frames=frames+1;
        end
    end
    reg [15:0] got;
    integer half=34;
    task access;
        input [14:0] addr; input rd; input [15:0] value;
        integer bitno;
        reg [31:0] outgoing;
        reg [15:0] incoming, header;
        begin
            header={addr,rd};
            outgoing={header[7:0],header[15:8],value[7:0],value[15:8]};
            cs=0; #80;
            for (bitno=31;bitno>=0;bitno=bitno-1) begin
                ck=0; tx=outgoing[bitno]; #(half);
                ck=1; incoming={incoming[14:0],rx}; #(half);
            end
            #100; cs=1; tx=0; #150;
            got={incoming[7:0],incoming[15:8]};
        end
    endtask
    task check;
        input [14:0] addr; input [15:0] exp;
        begin
            access(addr,1,0);
            if (got!==exp) $fatal(1,"at %h expected %h got %h",addr,exp,got);
        end
    endtask
    integer i;
    initial begin
        #1; reset=1; #300; reset=0; #300;
        check(0,16'h44e8); check(1,16'h05c3);
        check(15'h6f00,16'h4e46); check(15'h6f01,16'h4301);
        check(15'h6f02,0);
        // Unrelated transactions while the bad P123 is held low.
        access(15'h0010,0,16'h7219); check(15'h0010,16'h7219);
        access(15'h3000,0,16'h3412); access(15'h4000,1,0);
        access(15'h1000,1,0); access(15'h2000,1,0);
        access(15'h6000,0,16'hac01); access(15'h6803,0,16'hee00);
        access(15'h7001,0,16'h0002); check(15'h7001,16'h0002);
        access(15'h500a,0,16'h6253); check(15'h500a,16'h6253);
        if (frames!=0 || power!==0 || nss!==1 || sck!==0) $fatal(1,"leaked bus activity");
        access(15'h6f02,0,16'hac01); check(15'h6f02,2);
        access(15'h6f03,0,16'hee00);
        if (nss!==0) $fatal(1,"reader didn't start");
        check(0,16'h44e8); check(15'h6f02,3);
        #5500; check(15'h6f03,16'h0182);
        irq=1; #100; if (!irq_pi) $fatal(1,"lost IRQ"); check(15'h6f02,16'h010a);
        irq=0; ce1=1; check(15'h6f02,16'h0112); ce1=0;
        for(i=0;i<16;i=i+1) begin
            expected=16'h1600+i; reply=8'h91 ^ i;
            access(15'h6f03,0,expected); #8500;
            check(15'h6f03,((i+2)<<8)|reply);
        end
        if (frames!=17 || pdm_edges<100) $fatal(1,"missing transfers or PDM clock %d %d",frames,pdm_edges);
        expected=16'h8800; access(15'h6f03,0,expected);
        access(15'h6f03,0,16'hcc00); #8000;
        check(15'h6f02,16'h1206);
        access(15'h6f02,0,16'hde00);
        if (power || !nss || sck) $fatal(1,"not off");
        $display("PASS full core: %d SPI frames, PDM clock %d rising edges",frames,pdm_edges);
        $finish;
    end
    initial begin #1000000; $fatal(1,"timeout"); end
endmodule
