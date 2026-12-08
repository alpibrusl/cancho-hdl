// Hand-written board glue: top level of the stop design (rtl/stop.v). No serial port and no register block: the design is the
// same whatever is plugged into the board's USB socket, and it runs from flash with nothing attached.
//   kick   in   a header pin, pulled down: the controller's wire (3.3 V only)
//   power  out  a header pin: high closes the switch in the motors' supply. Low at reset and with no design loaded only if the
//               driver's input has its own pull-down: an unprogrammed pin is not driven.
// LED 0 is lit while power is on, LED 1 while tripped, LED 2 follows `kick` (active low).
`timescale 1ns/1ps
`default_nettype none
module top #(parameter CLKS_PER_MS = 27000, parameter MIN_MS = 10, parameter MAX_MS = 150, parameter ARM_EDGES = 8, parameter QUIET_MS = 1000)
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
