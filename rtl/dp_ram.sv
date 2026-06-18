// dp_ram.sv -- simple dual-port RAM: synchronous write, combinational
// (asynchronous) read. The caller is responsible for qualifying wr_en with
// any full/backpressure condition -- this module has no opinion on that.
module dp_ram #(
    parameter int WIDTH      = 8,
    parameter int DEPTH_LOG2 = 4
)(
    input  logic                  wr_clk,
    input  logic                  wr_en,
    input  logic [DEPTH_LOG2-1:0] wr_addr,
    input  logic [WIDTH-1:0]      wr_data,
    input  logic [DEPTH_LOG2-1:0] rd_addr,
    output logic [WIDTH-1:0]      rd_data
);

    localparam int DEPTH = 1 << DEPTH_LOG2;
    logic [WIDTH-1:0] mem [DEPTH];

    always_ff @(posedge wr_clk) begin
        if (wr_en)
            mem[wr_addr] <= wr_data;
    end

    assign rd_data = mem[rd_addr];

endmodule
