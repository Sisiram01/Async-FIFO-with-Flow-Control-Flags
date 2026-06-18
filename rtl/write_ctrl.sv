// write_ctrl.sv -- write-domain pointer management: maintains the binary
// and Gray-coded write pointer, derives the full flag from the synchronized
// Gray read pointer (top-two-bit-inverted comparison -- the standard
// wrap-aware technique), and derives an occupancy-based almost-full flag by
// converting the synchronized read pointer back to binary and comparing the
// pointer distance against a configurable threshold.
module write_ctrl #(
    parameter int DEPTH_LOG2 = 4,
    parameter int AF_THRESH  = (1 << DEPTH_LOG2) - 2
)(
    input  logic                  wr_clk,
    input  logic                  wr_rst_n,
    input  logic                  wr_req,
    input  logic [DEPTH_LOG2:0]   rd_ptr_gray_sync,
    output logic                  fifo_full,
    output logic                  fifo_almost_full,
    output logic [DEPTH_LOG2-1:0] wr_addr,
    output logic [DEPTH_LOG2:0]   wr_ptr_gray
);

    logic [DEPTH_LOG2:0] wr_ptr_bin, wr_ptr_bin_next, wr_ptr_gray_next;
    logic                full_next, almost_full_next;
    logic [DEPTH_LOG2:0] rd_ptr_bin_local;

    assign wr_addr          = wr_ptr_bin[DEPTH_LOG2-1:0];
    assign wr_ptr_bin_next  = wr_ptr_bin + (DEPTH_LOG2+1)'(wr_req && !fifo_full);
    assign wr_ptr_gray_next = (wr_ptr_bin_next >> 1) ^ wr_ptr_bin_next;

    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_ptr_bin  <= '0;
            wr_ptr_gray <= '0;
        end else begin
            wr_ptr_bin  <= wr_ptr_bin_next;
            wr_ptr_gray <= wr_ptr_gray_next;
        end
    end

    // Full: candidate next Gray pointer would equal the synced read pointer
    // with its top two bits inverted -- the write side has "lapped" the
    // read side by exactly one full trip around the buffer.
    assign full_next = (wr_ptr_gray_next == {~rd_ptr_gray_sync[DEPTH_LOG2 -: 2],
                                              rd_ptr_gray_sync[DEPTH_LOG2-2:0]});

    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) fifo_full <= 1'b0;
        else           fifo_full <= full_next;
    end

    // Gray -> binary, needed to compute an occupancy count (a Gray-coded
    // pointer can't be subtracted directly and give a meaningful distance).
    function automatic logic [DEPTH_LOG2:0] gray_to_bin(input logic [DEPTH_LOG2:0] g);
        logic [DEPTH_LOG2:0] b;
        int k;
        b[DEPTH_LOG2] = g[DEPTH_LOG2];
        for (k = DEPTH_LOG2 - 1; k >= 0; k--)
            b[k] = b[k+1] ^ g[k];
        return b;
    endfunction

    always_comb rd_ptr_bin_local = gray_to_bin(rd_ptr_gray_sync);
    assign almost_full_next = ((wr_ptr_bin_next - rd_ptr_bin_local) >= (DEPTH_LOG2+1)'(AF_THRESH));

    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) fifo_almost_full <= 1'b0;
        else           fifo_almost_full <= almost_full_next;
    end

endmodule
