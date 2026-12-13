// Test bench of the stop design, test code only. Time is scaled (CLKS_PER_MS = 200) so the bench is short; the window (10 to 150 ms),
// the eight edges and the second of quiet are the real ones.
`timescale 1ns/1ps
module stop_tb;
    localparam CLK_NS = 38; localparam MS_NS = 200 * CLK_NS;
    reg clk = 0; always #(CLK_NS/2) clk = ~clk;
    reg kick = 1'b0; wire power; wire [5:0] led;
    top #(.CLKS_PER_MS(200), .MIN_MS(10), .MAX_MS(150), .ARM_EDGES(8), .QUIET_MS(1000)) dut (.clk(clk), .kick(kick), .power(power), .led(led));
    integer passed = 0, failed = 0, k; time t0, t1;
    task want(input [383:0] what, input got, input exp); begin
        if (got === exp) passed = passed + 1; else begin failed = failed + 1; $display("FAIL: %0s: power %b, want %b", what, got, exp); end end endtask
    task edges(input integer n, input integer gap_ms); integer i; begin for (i = 0; i < n; i = i + 1) begin #(gap_ms * MS_NS); kick = ~kick; end end endtask
    task settle; begin #(8 * CLK_NS); end endtask
    initial begin
        #(40 * CLK_NS);
        want("at reset", power, 1'b0);
        #(500 * MS_NS); want("a level that never changes", power, 1'b0);
        edges(7, 50); settle; want("seven edges in time", power, 1'b0);
        edges(1, 50); settle; want("the eighth", power, 1'b1);
        want("LED 0 lit with power", led[0], 1'b0);
        edges(40, 50); settle; want("forty more at 50 ms", power, 1'b1);
        edges(10, 12); settle; want("ten at 12 ms", power, 1'b1);
        edges(10, 140); settle; want("ten at 140 ms", power, 1'b1);
        // the loop stops: when does power drop?
        t0 = $time; k = 0; while (power === 1'b1 && k < 400 * 200) begin @(posedge clk); k = k + 1; end t1 = $time;
        want("no edge: power dropped", power, 1'b0);
        if ((t1 - t0) >= 141 * MS_NS && (t1 - t0) <= 152 * MS_NS) passed = passed + 1;
        else begin failed = failed + 1; $display("FAIL: dropped %0d ms after the last check, want 150 (the last edge was settle before)", (t1 - t0) / MS_NS); end
        $display("power dropped %0d clocks after the last edge's settle (150 ms is %0d)", (t1 - t0) / CLK_NS, 150 * 200);
        want("LED 1 lit when tripped", led[1], 1'b0);
        edges(20, 50); settle; want("kicked again at once after a trip", power, 1'b0);
        #(940 * MS_NS); edges(8, 50); settle; want("eight edges after 990 ms of quiet", power, 1'b0);   // 940 and the first edge's 50
        #(1010 * MS_NS); edges(7, 50); settle; want("seven edges after a second of quiet", power, 1'b0);
        edges(1, 50); settle; want("the eighth after a second of quiet", power, 1'b1);
        edges(1, 3); settle; want("an edge 3 ms after another, with power on", power, 1'b0);
        #(1010 * MS_NS);
        edges(200, 2); settle; want("two hundred edges 2 ms apart", power, 1'b0);
        #(1010 * MS_NS);
        edges(30, 300); settle; want("thirty edges 300 ms apart", power, 1'b0);
        #(1010 * MS_NS);
        edges(5, 50); edges(1, 3); edges(7, 50); settle; want("a run of five, one too soon, then seven", power, 1'b0);
        edges(1, 50); settle; want("and the eighth of the new run", power, 1'b1);
        #(1 * MS_NS); want("still on before the pause", power, 1'b1);
        $display("RESULT: %0d passed, %0d failed", passed, failed);
        $finish;
    end
endmodule
