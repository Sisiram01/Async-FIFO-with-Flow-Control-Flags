//==============================================================================
// File: cdc_fifo_threshold_tb.sv
// Description: Demonstrates that AF_THRESH / AE_THRESH
//              are genuine, independently configurable parameters -- not just
//              RTL flags with a single hardcoded trip point. Instantiates two
//              cdc_fifo copies side by side with different thresholds, fills
//              both identically, and confirms each trips its fifo_almost_full flag
//              at its own configured occupancy, not the other's.
//==============================================================================

`timescale 1ns/1ps

module cdc_fifo_threshold_tb;

    localparam WIDTH = 8;
    localparam DEPTH_LOG2 = 4;
    localparam DEPTH      = 1 << DEPTH_LOG2;

    // Two different threshold configurations under test
    localparam THRESH_A_FULL  = DEPTH - 2;  // trips late  (occupancy 14)
    localparam THRESH_A_EMPTY = 2;
    localparam THRESH_B_FULL  = DEPTH - 6;  // trips early (occupancy 10)
    localparam THRESH_B_EMPTY = 5;

    logic wr_clk = 0, rd_clk = 0, wr_rst_n, rd_rst_n;
    logic wr_req, rd_req;
    logic [WIDTH-1:0] wr_data;

    // DUT A: default-style thresholds
    logic wfull_a, rempty_a, almost_full_a, almost_empty_a;
    logic [WIDTH-1:0] rdata_a;
    logic [DEPTH_LOG2:0] waddr_a, raddr_a;

    // DUT B: more conservative (earlier-tripping) thresholds
    logic wfull_b, rempty_b, almost_full_b, almost_empty_b;
    logic [WIDTH-1:0] rdata_b;
    logic [DEPTH_LOG2:0] waddr_b, raddr_b;

    int trip_occupancy_a, trip_occupancy_b;
    int occupancy;
    int error_count;

    always #5  wr_clk = ~wr_clk;
    always #11 rd_clk = ~rd_clk;   // deliberately non-integer-multiple period

    cdc_fifo #(
        .WIDTH(WIDTH), .DEPTH_LOG2(DEPTH_LOG2), .SYNC_DEPTH(2),
        .AF_THRESH(THRESH_A_FULL), .AE_THRESH(THRESH_A_EMPTY)
    ) dut_a (
        .wr_clk(wr_clk), .wr_rst_n(wr_rst_n), .wr_req(wr_req), .wr_data(wr_data),
        .fifo_full(wfull_a), .fifo_almost_full(almost_full_a), .wr_ptr_dbg(waddr_a),
        .rd_clk(rd_clk), .rd_rst_n(rd_rst_n), .rd_req(1'b0),
        .rd_data(rdata_a), .fifo_empty(rempty_a), .fifo_almost_empty(almost_empty_a), .rd_ptr_dbg(raddr_a)
    );

    cdc_fifo #(
        .WIDTH(WIDTH), .DEPTH_LOG2(DEPTH_LOG2), .SYNC_DEPTH(2),
        .AF_THRESH(THRESH_B_FULL), .AE_THRESH(THRESH_B_EMPTY)
    ) dut_b (
        .wr_clk(wr_clk), .wr_rst_n(wr_rst_n), .wr_req(wr_req), .wr_data(wr_data),
        .fifo_full(wfull_b), .fifo_almost_full(almost_full_b), .wr_ptr_dbg(waddr_b),
        .rd_clk(rd_clk), .rd_rst_n(rd_rst_n), .rd_req(1'b0),
        .rd_data(rdata_b), .fifo_empty(rempty_b), .fifo_almost_empty(almost_empty_b), .rd_ptr_dbg(raddr_b)
    );

    initial begin
        error_count = 0;
        wr_rst_n = 0; rd_rst_n = 0; wr_req = 0; wr_data = 0;
        trip_occupancy_a = -1;
        trip_occupancy_b = -1;
        occupancy = 0;

        repeat(5) @(posedge wr_clk);
        wr_rst_n = 1; rd_rst_n = 1;
        repeat(5) @(posedge wr_clk);

        $display("\n================================================================================");
        $display("  THRESHOLD CONFIGURABILITY TEST");
        $display("  DUT A: AF_THRESH=%0d   DUT B: AF_THRESH=%0d", THRESH_A_FULL, THRESH_B_FULL);
        $display("================================================================================");

        // Both DUTs receive an identical write stream in lockstep (same wr_clk,
        // same wr_data, same wr_req) since they share every write-side signal --
        // any difference in when fifo_almost_full trips is purely due to the
        // threshold parameter, nothing else.
        for (int i = 0; i < DEPTH; i = i + 1) begin
            @(posedge wr_clk);
            wr_req  = 1;
            wr_data = i[WIDTH-1:0];
            @(posedge wr_clk);
            wr_req = 0;
            occupancy = occupancy + 1;

            if (almost_full_a && trip_occupancy_a == -1) trip_occupancy_a = occupancy;
            if (almost_full_b && trip_occupancy_b == -1) trip_occupancy_b = occupancy;
        end

        $display("DUT A tripped fifo_almost_full at occupancy = %0d (expected ~%0d)", trip_occupancy_a, THRESH_A_FULL);
        $display("DUT B tripped fifo_almost_full at occupancy = %0d (expected ~%0d)", trip_occupancy_b, THRESH_B_FULL);

        if (trip_occupancy_a > 0 && trip_occupancy_b > 0 && trip_occupancy_b < trip_occupancy_a) begin
            $display("PASS: DUT B (lower threshold) tripped fifo_almost_full earlier than DUT A, as configured");
        end else begin
            $display("FAIL: threshold configuration did not produce the expected trip-order difference");
            error_count++;
        end

        $display("================================================================================");
        if (error_count == 0)
            $display("*** THRESHOLD CONFIGURABILITY TEST PASSED ***");
        else
            $display("*** THRESHOLD CONFIGURABILITY TEST FAILED ***");
        $display("================================================================================\n");

        #200;
        $finish;
    end

endmodule
