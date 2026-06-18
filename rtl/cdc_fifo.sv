// cdc_fifo.sv -- top-level asynchronous FIFO. Wires together write_ctrl,
// read_ctrl, two instances of the generic sync2ff synchronizer (one per
// crossing direction), and dp_ram.
module cdc_fifo #(
    parameter int WIDTH      = 8,
    parameter int DEPTH_LOG2 = 4,
    parameter int SYNC_DEPTH = 2,
    parameter int AF_THRESH  = (1 << DEPTH_LOG2) - 2,
    parameter int AE_THRESH  = 2
)(
    // Write domain
    input  logic             wr_clk,
    input  logic             wr_rst_n,
    input  logic             wr_req,
    input  logic [WIDTH-1:0] wr_data,
    output logic             fifo_full,
    output logic             fifo_almost_full,
    output logic [DEPTH_LOG2:0] wr_ptr_dbg,

    // Read domain
    input  logic             rd_clk,
    input  logic             rd_rst_n,
    input  logic             rd_req,
    output logic [WIDTH-1:0] rd_data,
    output logic             fifo_empty,
    output logic             fifo_almost_empty,
    output logic [DEPTH_LOG2:0] rd_ptr_dbg
);

    logic [DEPTH_LOG2:0]   wr_ptr_gray, rd_ptr_gray;
    logic [DEPTH_LOG2:0]   wr_ptr_gray_sync, rd_ptr_gray_sync;
    logic [DEPTH_LOG2-1:0] wr_addr, rd_addr;

    assign wr_ptr_dbg = wr_ptr_gray;
    assign rd_ptr_dbg = rd_ptr_gray;

    write_ctrl #(
        .DEPTH_LOG2(DEPTH_LOG2),
        .AF_THRESH (AF_THRESH)
    ) u_write_ctrl (
        .wr_clk           (wr_clk),
        .wr_rst_n         (wr_rst_n),
        .wr_req           (wr_req),
        .rd_ptr_gray_sync (rd_ptr_gray_sync),
        .fifo_full        (fifo_full),
        .fifo_almost_full (fifo_almost_full),
        .wr_addr          (wr_addr),
        .wr_ptr_gray      (wr_ptr_gray)
    );

    read_ctrl #(
        .DEPTH_LOG2(DEPTH_LOG2),
        .AE_THRESH (AE_THRESH)
    ) u_read_ctrl (
        .rd_clk            (rd_clk),
        .rd_rst_n          (rd_rst_n),
        .rd_req            (rd_req),
        .wr_ptr_gray_sync  (wr_ptr_gray_sync),
        .fifo_empty        (fifo_empty),
        .fifo_almost_empty (fifo_almost_empty),
        .rd_addr           (rd_addr),
        .rd_ptr_gray       (rd_ptr_gray)
    );

    // Read pointer (Gray) crossing into the write domain
    sync2ff #(
        .WIDTH (DEPTH_LOG2+1),
        .STAGES(SYNC_DEPTH)
    ) u_sync_rd2wr (
        .clk   (wr_clk),
        .rst_n (wr_rst_n),
        .d_in  (rd_ptr_gray),
        .q_out (rd_ptr_gray_sync)
    );

    // Write pointer (Gray) crossing into the read domain
    sync2ff #(
        .WIDTH (DEPTH_LOG2+1),
        .STAGES(SYNC_DEPTH)
    ) u_sync_wr2rd (
        .clk   (rd_clk),
        .rst_n (rd_rst_n),
        .d_in  (wr_ptr_gray),
        .q_out (wr_ptr_gray_sync)
    );

    dp_ram #(
        .WIDTH     (WIDTH),
        .DEPTH_LOG2(DEPTH_LOG2)
    ) u_dp_ram (
        .wr_clk (wr_clk),
        .wr_en  (wr_req && !fifo_full),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .rd_addr(rd_addr),
        .rd_data(rd_data)
    );

endmodule
