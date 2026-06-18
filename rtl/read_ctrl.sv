// read_ctrl.sv -- read-domain mirror of write_ctrl. Empty is a direct Gray
// pointer equality check (no bit-inversion trick needed on this side);
// almost-empty uses the same binary-occupancy technique as write_ctrl's
// almost-full, just evaluated from the read domain's point of view.
module read_ctrl #(
    parameter int DEPTH_LOG2 = 4,
    parameter int AE_THRESH  = 2
)(
    input  logic                  rd_clk,
    input  logic                  rd_rst_n,
    input  logic                  rd_req,
    input  logic [DEPTH_LOG2:0]   wr_ptr_gray_sync,
    output logic                  fifo_empty,
    output logic                  fifo_almost_empty,
    output logic [DEPTH_LOG2-1:0] rd_addr,
    output logic [DEPTH_LOG2:0]   rd_ptr_gray
);

    logic [DEPTH_LOG2:0] rd_ptr_bin, rd_ptr_bin_next, rd_ptr_gray_next;
    logic                empty_next, almost_empty_next;
    logic [DEPTH_LOG2:0] wr_ptr_bin_local;

    assign rd_addr          = rd_ptr_bin[DEPTH_LOG2-1:0];
    assign rd_ptr_bin_next  = rd_ptr_bin + (DEPTH_LOG2+1)'(rd_req && !fifo_empty);
    assign rd_ptr_gray_next = (rd_ptr_bin_next >> 1) ^ rd_ptr_bin_next;

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_ptr_bin  <= '0;
            rd_ptr_gray <= '0;
        end else begin
            rd_ptr_bin  <= rd_ptr_bin_next;
            rd_ptr_gray <= rd_ptr_gray_next;
        end
    end

    // Empty: candidate next Gray pointer has caught up exactly to the
    // synced write pointer -- nothing left unread.
    assign empty_next = (rd_ptr_gray_next == wr_ptr_gray_sync);

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) fifo_empty <= 1'b1;
        else           fifo_empty <= empty_next;
    end

    function automatic logic [DEPTH_LOG2:0] gray_to_bin(input logic [DEPTH_LOG2:0] g);
        logic [DEPTH_LOG2:0] b;
        int k;
        b[DEPTH_LOG2] = g[DEPTH_LOG2];
        for (k = DEPTH_LOG2 - 1; k >= 0; k--)
            b[k] = b[k+1] ^ g[k];
        return b;
    endfunction

    always_comb wr_ptr_bin_local = gray_to_bin(wr_ptr_gray_sync);
    assign almost_empty_next = ((wr_ptr_bin_local - rd_ptr_bin_next) <= (DEPTH_LOG2+1)'(AE_THRESH));

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) fifo_almost_empty <= 1'b1;
        else           fifo_almost_empty <= almost_empty_next;
    end

endmodule
