// sync2ff.sv -- generic N-stage flip-flop synchronizer for crossing a
// Gray-coded bus into a foreign clock domain. Used twice by cdc_fifo (once
// per direction) instead of maintaining two near-identical direction-specific
// synchronizer modules.
module sync2ff #(
    parameter int WIDTH  = 5,
    parameter int STAGES = 2
)(
    input  logic             clk,
    input  logic             rst_n,
    input  logic [WIDTH-1:0] d_in,
    output logic [WIDTH-1:0] q_out
);

    (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] stage [STAGES];
    int i;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < STAGES; i++)
                stage[i] <= '0;
        end else begin
            stage[0] <= d_in;
            for (i = 1; i < STAGES; i++)
                stage[i] <= stage[i-1];
        end
    end

    assign q_out = stage[STAGES-1];

endmodule
