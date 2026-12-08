// Hand-written board glue (not generated): a stop that needs no host, no register and no serial port. One input, `kick`, a wire another
// machine toggles while its control loop is alive; one output, `power`, which holds a switch in a motor supply closed.
//
//   power is on    after ARM_EDGES edges of `kick` in a row, each between MIN_MS and MAX_MS after the one before
//   power drops    when MAX_MS pass with no edge (the loop stopped), or an edge comes sooner than MIN_MS (a loop that spins, or noise)
//   and stays off  until `kick` has been still for QUIET_MS and the edges are counted again from none
//
// So a wire that is not connected, a level that never changes, one stray edge and a burst of noise all mean no power. `kick` is
// asynchronous to the clock: two flops before anything reads it. Milliseconds are counted from the clock (27 MHz on the board).
`timescale 1ns/1ps
`default_nettype none
module stop #(parameter CLKS_PER_MS = 27000, parameter MIN_MS = 10, parameter MAX_MS = 150, parameter ARM_EDGES = 8, parameter QUIET_MS = 1000) (
    input  wire clk,
    input  wire rst_n,
    input  wire kick,
    output wire power,
    output wire tripped
);
    localparam IDLE = 2'd0, ON = 2'd1, TRIPPED = 2'd2;
    reg [1:0]  state;
    reg        kick_m, kick_s, kick_p;
    reg [15:0] age;        // ms since the last edge, held at its top
    reg [14:0] sub;
    reg [7:0]  count;      // edges in a row that were in time
    wire edge_now = kick_s != kick_p;
    assign power   = state == ON;
    assign tripped = state == TRIPPED;
    always @(posedge clk) begin
        kick_m <= kick; kick_s <= kick_m; kick_p <= kick_s;
        if (!rst_n) begin
            state <= IDLE; age <= 16'hFFFF; sub <= 15'd0; count <= 8'd0;
        end else begin
            if (edge_now) begin
                age <= 16'd0; sub <= 15'd0;
            end else if (sub == CLKS_PER_MS - 1) begin
                sub <= 15'd0;
                if (age != 16'hFFFF) age <= age + 16'd1;
            end else sub <= sub + 15'd1;
            case (state)
                IDLE: begin
                    if (edge_now) begin
                        if (age < MIN_MS) count <= 8'd0;                       // too soon: not a loop's edge
                        else if (age >= MAX_MS) count <= 8'd1;                 // the first of a new run
                        else if (count + 8'd1 >= ARM_EDGES) begin count <= 8'd0; state <= ON; end
                        else count <= count + 8'd1;
                    end else if (age >= MAX_MS) count <= 8'd0;
                end
                ON: begin
                    if (edge_now && age < MIN_MS) state <= TRIPPED;
                    else if (!edge_now && age >= MAX_MS) state <= TRIPPED;
                end
                default: begin                                                 // TRIPPED (and the unused code): off until quiet
                    count <= 8'd0;
                    if (!edge_now && age >= QUIET_MS) state <= IDLE;
                end
            endcase
        end
    end
endmodule
`default_nettype wire
