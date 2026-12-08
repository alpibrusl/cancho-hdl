// Hand-written board glue: top level of the stop design (rtl/stop.v). No serial port and no register block: the design is the
// same whatever is plugged into the board's USB socket, and it runs from flash with nothing attached.
//   kick   in   a header pin, pulled down: the controller's wire (3.3 V only)
//   power  out  a header pin: high closes the switch in the motors' supply. Low at reset and with no design loaded only if the
//               driver's input has its own pull-down: an unprogrammed pin is not driven.
// The board's window is 10 ms to 2 s, with three seconds of quiet after a trip: a kernel on a real Pi 4 held its loop for more than
// 150 ms in ordinary work (docs/fpga-experiments.md). rtl/stop.v's own defaults are the first, shorter ones, which the bench uses.
// LED 0 is lit while power is on, LED 1 while tripped, LED 2 follows `kick` (active low).
`timescale 1ns/1ps
`default_nettype none
module top #(parameter CLKS_PER_MS = 27000, parameter MIN_MS = 10, parameter MAX_MS = 2000, parameter ARM_EDGES = 8, parameter QUIET_MS = 3000)
    (input wire clk, input wire kick, output wire power, output wire [5:0] led);
    reg [3:0] rst_cnt = 4'd0;
    wire rst_n = &rst_cnt;
    always @(posedge clk) if (!rst_n) rst_cnt <= rst_cnt + 4'd1;
    wire tripped, on;
    stop #(.CLKS_PER_MS(CLKS_PER_MS), .MIN_MS(MIN_MS), .MAX_MS(MAX_MS), .ARM_EDGES(ARM_EDGES), .QUIET_MS(QUIET_MS))
        u_stop (.clk(clk), .rst_n(rst_n), .kick(kick), .power(on), .tripped(tripped));
    assign power = on;
    assign led = ~{3'b0, kick, tripped, on};
endmodule
`default_nettype wire
