// SPDX-License-Identifier: GPL-3.0-or-later
// 150 MHz Wishbone domain. Every accepted command produces exactly one
// 16-clock mode-0 SPI transaction. No CE1, SCK or MOSI pass-through.
module wb_pn512 #(
    parameter integer DIV_BITS = 5,
    parameter integer LEASE_BITS = 29
)(
    input clk, input reset, input stb, input we, input [14:0] addr,
    input [15:0] din, output reg [15:0] dout, output reg ack,
    input ce1_sense, input irq, input miso,
    output nss, output sck, output mosi, output nrstpd
);
    // 6F00..6F03 only. 6000 playback and 6802..6803 are reserved.
    wire selected = stb && addr[14:2] == 13'h1bc0;
    reg [1:0] irq_sync = 0, ce_sync = 0, miso_sync = 0;
    always @(posedge clk) begin
        irq_sync <= {irq_sync[0],irq};
        ce_sync <= {ce_sync[0],ce1_sense};
        miso_sync <= {miso_sync[0],miso};
    end
    reg [LEASE_BITS-1:0] idle_ticks = 0;
    reg powered = 0, overrun = 0, busy = 0;
    reg [DIV_BITS-1:0] divider = 0;
    reg [5:0] phase = 0;
    reg [15:0] shifter = 0;
    reg [7:0] receive = 0;
    reg [7:0] response = 0, completed = 0;
    assign nrstpd = powered;
    assign nss = !busy;
    assign sck = busy && phase[0];
    assign mosi = busy && shifter[15];
    initial begin
        ack = 0;
        dout = 0;
    end

    // Like the other creator_core slaves, use a registered acknowledge.
    // The original SPI master holds strobe through its wait state.
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            ack <= 0;
            dout <= 0;
        end else begin
            ack <= selected && !ack;
            if (selected && !ack) begin
                case (addr[1:0])
                    0: dout <= 16'h4e46;
                    1: dout <= 16'h4301;
                    2: dout <= {completed, 3'b0, ce_sync[1], irq_sync[1],
                                overrun, powered, busy};
                    3: dout <= {completed, response};
                endcase
            end
        end
    end
    // Register the write before it fans out to the local state machine.
    // The Pi transaction gap is many core clocks. Reads keep the original
    // one-cycle Wishbone response, including for unrelated bus addresses.
    reg stop_cmd = 0, arm_cmd = 0, send_cmd = 0;
    reg [15:0] command = 0;
    wire accept = selected && !ack && we;
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            stop_cmd <= 0;
            arm_cmd <= 0;
            send_cmd <= 0;
            command <= 0;
        end else begin
            stop_cmd <= accept && addr[1:0] == 2 && din == 16'hde00;
            arm_cmd <= accept && addr[1:0] == 2 && din == 16'hac01;
            send_cmd <= accept && addr[1:0] == 3;
            command <= din;
        end
    end
    // Limit the reset/enable fanout on the bus. Watchdog starts from
    // zero after power-on or the final clock of every frame.
    always @(posedge clk) begin
        if (!powered || busy || arm_cmd || reset)
            idle_ticks <= 0;
        else
            idle_ticks <= idle_ticks + 1'b1;
    end
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            powered <= 0;
            overrun <= 0;
            busy <= 0;
            divider <= 0;
            phase <= 0;
            shifter <= 0;
            receive <= 0;
            completed <= 0;
            response <= 0;
        end else if (stop_cmd) begin
            // Immediate power-down also aborts a partially completed frame.
            powered <= 0;
            busy <= 0;
            phase <= 0;
            overrun <= 0;
        end else if (busy) begin
            if (arm_cmd || send_cmd) overrun <= 1;
            divider <= divider + 1'b1;
            if (&divider) begin
                if (!phase[0]) begin
                    // Capture the stable input on each rising edge.
                    if (phase != 32) receive <= {receive[6:0],miso_sync[1]};
                end else begin
                    shifter <= {shifter[14:0],1'b0};
                end
                phase <= phase + 1'b1;
                if (phase == 32) begin
                    busy <= 0;
                    phase <= 0;
                    completed <= completed + 1'b1;
                    response <= receive;
                end
            end
        end else if (arm_cmd) begin
            powered <= 1;
            overrun <= 0;
        end else if (send_cmd && powered) begin
            busy <= 1;
            phase <= 0;
            divider <= 0;
            shifter <= command;
        end else if (powered) begin
            if (&idle_ticks) powered <= 0;
        end
    end
endmodule
