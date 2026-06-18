//==============================================================================
// File: cdc_fifo_tb.sv
// Description: Complete testbench for async FIFO - ModelSim compatible
//==============================================================================

`timescale 1ns/1ps

module cdc_fifo_tb;

    // Parameters
    parameter WIDTH = 8;
    parameter DEPTH_LOG2 = 4;
    parameter DEPTH = 1 << DEPTH_LOG2;
    parameter WCLK_PERIOD = 10;
    parameter RCLK_PERIOD = 20;
    
    // Signals
    logic                   wr_clk;
    logic                   rd_clk;
    logic                   wr_rst_n;
    logic                   rd_rst_n;
    logic                   wr_req;
    logic                   rd_req;
    logic [WIDTH-1:0]  wr_data;
    logic [WIDTH-1:0]  rd_data;
    logic                   fifo_full;
    logic                   fifo_empty;
    logic                   fifo_almost_full;
    logic                   fifo_almost_empty;
    logic [DEPTH_LOG2:0]    wr_ptr_dbg;
    logic [DEPTH_LOG2:0]    rd_ptr_dbg;
    
    // Test variables
    int test_num;
    int error_count;
    int pass_count;
    logic [WIDTH-1:0] write_queue[$];
    logic [WIDTH-1:0] read_queue[$];

    //==========================================================================
    // Scoreboard
    //
    // Formal self-checking architecture: every successful write pushes the
    // expected value into the scoreboard's reference queue; every successful
    // read immediately pops and compares against it. This checks data
    // integrity in real time (every read), rather than only at the batch
    // verify_data() call points the original testbench used.
    //==========================================================================
    class Scoreboard;
        logic [WIDTH-1:0] expected_q[$];
        int match_count;
        int mismatch_count;

        function new();
            match_count    = 0;
            mismatch_count = 0;
        endfunction

        function void push_expected(logic [WIDTH-1:0] data);
            expected_q.push_back(data);
        endfunction

        function void check(logic [WIDTH-1:0] actual);
            logic [WIDTH-1:0] expected;
            if (expected_q.size() == 0) begin
                $display("SCOREBOARD ERROR [%0t]: unexpected read (0x%02h) with no data expected!",
                          $time, actual);
                mismatch_count++;
                return;
            end
            expected = expected_q.pop_front();
            if (actual !== expected) begin
                $display("SCOREBOARD MISMATCH [%0t]: expected=0x%02h actual=0x%02h",
                          $time, expected, actual);
                mismatch_count++;
            end else begin
                match_count++;
            end
        endfunction

        function void report();
            $display("Scoreboard: %0d matches, %0d mismatches, %0d entries still pending",
                      match_count, mismatch_count, expected_q.size());
        endfunction
    endclass

    Scoreboard sb;
    
    //==========================================================================
    // Clock Generation
    //==========================================================================
    initial begin
        wr_clk = 0;
        forever #(WCLK_PERIOD/2) wr_clk = ~wr_clk;
    end
    
    initial begin
        rd_clk = 0;
        forever #(RCLK_PERIOD/2) rd_clk = ~rd_clk;
    end
    
    //==========================================================================
    // DUT Instantiation
    //==========================================================================
    cdc_fifo #(
        .WIDTH(WIDTH),
        .DEPTH_LOG2(DEPTH_LOG2),
        .SYNC_DEPTH(2),
        .AF_THRESH(DEPTH - 2),
        .AE_THRESH(2)
    ) dut (
        .wr_clk         (wr_clk),
        .wr_rst_n       (wr_rst_n),
        .wr_req         (wr_req),
        .wr_data        (wr_data),
        .fifo_full        (fifo_full),
        .fifo_almost_full  (fifo_almost_full),
        .wr_ptr_dbg        (wr_ptr_dbg),
        .rd_clk         (rd_clk),
        .rd_rst_n       (rd_rst_n),
        .rd_req         (rd_req),
        .rd_data        (rd_data),
        .fifo_empty       (fifo_empty),
        .fifo_almost_empty (fifo_almost_empty),
        .rd_ptr_dbg        (rd_ptr_dbg)
    );

    //==========================================================================
    // SystemVerilog Assertions (SVA)
    //
    // Simple, targeted properties -- not a full formal suite, but each one
    // catches a real, specific class of bug rather than restating what the
    // directed tests already check in software.
    //==========================================================================

    // 1. Write pointer must not advance while the FIFO reports full, even if
    //    wr_req is asserted (the DUT should reject the write internally).
    property wfull_blocks_advance;
        @(posedge wr_clk) disable iff (!wr_rst_n)
        (fifo_full && wr_req) |=> $stable(wr_ptr_dbg);
    endproperty
    assert property (wfull_blocks_advance)
        else $display("ASSERTION FAILED [%0t]: wr_ptr_dbg advanced while FIFO full", $time);

    // 2. Read pointer must not advance while the FIFO reports empty, even if
    //    rd_req is asserted.
    property rempty_blocks_advance;
        @(posedge rd_clk) disable iff (!rd_rst_n)
        (fifo_empty && rd_req) |=> $stable(rd_ptr_dbg);
    endproperty
    assert property (rempty_blocks_advance)
        else $display("ASSERTION FAILED [%0t]: rd_ptr_dbg advanced while FIFO empty", $time);

    // 3. Immediately after write-domain reset releases, full must not be set
    //    (a freshly reset FIFO cannot already be full).
    property reset_clears_full;
        @(posedge wr_clk)
        $rose(wr_rst_n) |=> !fifo_full;
    endproperty
    assert property (reset_clears_full)
        else $display("ASSERTION FAILED [%0t]: fifo_full asserted right after wr_rst_n release", $time);

    // 4. Immediately after read-domain reset releases, empty must be set
    //    (a freshly reset FIFO must report empty).
    property reset_sets_empty;
        @(posedge rd_clk)
        $rose(rd_rst_n) |=> fifo_empty;
    endproperty
    assert property (reset_sets_empty)
        else $display("ASSERTION FAILED [%0t]: fifo_empty not asserted right after rd_rst_n release", $time);
    
    //==========================================================================
    // Waveform Dump
    //==========================================================================
    initial begin
        $dumpfile("cdc_fifo_tb.vcd");
        $dumpvars(0, cdc_fifo_tb);
    end
    
    //==========================================================================
    // Test Stimulus
    //==========================================================================
    initial begin
        // Initialize
        test_num = 0;
        error_count = 0;
        pass_count = 0;
        sb = new();
        wr_rst_n = 0;
        rd_rst_n = 0;
        wr_req = 0;
        rd_req = 0;
        wr_data = 0;
        
        // Display test header
        $display("\n");
        $display("================================================================================");
        $display("                    CDC_FIFO TESTBENCH START");
        $display("================================================================================");
        $display("WIDTH = %0d, DEPTH_LOG2 = %0d, DEPTH = %0d", WIDTH, DEPTH_LOG2, DEPTH);
        $display("WCLK = %0d MHz, RCLK = %0d MHz", 1000/WCLK_PERIOD, 1000/RCLK_PERIOD);
        $display("================================================================================\n");
        
        // Reset
        apply_reset();
        
        // Run all tests
        test_1_basic_write_read();
        test_2_fill_empty();
        test_3_full_flag();
        test_4_empty_flag();
        test_5_wrap_around();
        test_6_random_write_read();
        test_7_back_to_back();
        test_8_fast_write_slow_read();
        test_9_slow_write_fast_read();
        test_10_burst_operations();
        test_11_corner_cases();
        test_12_stress_test();
        test_13_almost_flags();
        test_14_reset_with_data_present();
        test_15_independent_domain_reset();
        test_16_reset_while_other_domain_running();
        test_17_simultaneous_rw_full_boundary();
        test_18_simultaneous_rw_empty_boundary();
        
        // Final report
        final_report();
        
        // End simulation
        #1000;
        $finish;
    end
    
    //==========================================================================
    // Reset Task
    //==========================================================================
    task apply_reset();
        $display("[%0t] Applying Reset...", $time);
        wr_rst_n = 0;
        rd_rst_n = 0;
        wr_req = 0;
        rd_req = 0;
        repeat(10) @(posedge wr_clk);
        repeat(10) @(posedge rd_clk);
        wr_rst_n = 1;
        rd_rst_n = 1;
        repeat(5) @(posedge wr_clk);
        repeat(5) @(posedge rd_clk);
        $display("[%0t] Reset Complete\n", $time);
    endtask
    
    //==========================================================================
    // Write Task
    //==========================================================================
    task write_data(input logic [WIDTH-1:0] data);
        @(posedge wr_clk);
        if (!fifo_full) begin
            wr_req = 1;
            wr_data = data;
            write_queue.push_back(data);
            sb.push_expected(data);
            $display("[%0t] Write: Data=0x%02h, Full=%0b, AlmostFull=%0b", $time, data, fifo_full, fifo_almost_full);
        end else begin
            wr_req = 0;
            $display("[%0t] Write: FIFO FULL - Cannot write 0x%02h", $time, data);
        end
        @(posedge wr_clk);
        wr_req = 0;
    endtask
    
    //==========================================================================
    // Read Task
    //==========================================================================
    task read_data(output logic [WIDTH-1:0] data);
        @(posedge rd_clk);
        if (!fifo_empty) begin
            rd_req = 1;
            @(posedge rd_clk);
            data = rd_data;
            rd_req = 0;
            read_queue.push_back(data);
            sb.check(data);
            $display("[%0t] Read: Data=0x%02h, Empty=%0b, AlmostEmpty=%0b", $time, data, fifo_empty, fifo_almost_empty);
        end else begin
            rd_req = 0;
            data = 'x;
            $display("[%0t] Read: FIFO EMPTY - Cannot read", $time);
        end
    endtask
    
    //==========================================================================
    // Verification Task
    //==========================================================================
    task verify_data();
        int num_mismatches;
        int num_correct;
        logic [WIDTH-1:0] expected_data;
        logic [WIDTH-1:0] actual_data;
        
        num_mismatches = 0;
        num_correct = 0;
        
        if (write_queue.size() != read_queue.size()) begin
            $display("ERROR: Write queue size (%0d) != Read queue size (%0d)", 
                     write_queue.size(), read_queue.size());
            error_count++;
            return;
        end
        
        while (write_queue.size() > 0) begin
            expected_data = write_queue.pop_front();
            actual_data = read_queue.pop_front();
            
            if (expected_data === actual_data) begin
                num_correct = num_correct + 1;
            end else begin
                $display("ERROR: Data mismatch! Expected=0x%02h, Got=0x%02h", 
                         expected_data, actual_data);
                num_mismatches = num_mismatches + 1;
            end
        end
        
        if (num_mismatches == 0 && num_correct > 0) begin
            $display("PASS: All %0d data verified correctly", num_correct);
            pass_count = pass_count + 1;
        end else if (num_mismatches > 0) begin
            $display("FAIL: %0d mismatches found", num_mismatches);
            error_count = error_count + 1;
        end
    endtask
    
    //==========================================================================
    // Test 1: Basic Write and Read
    //==========================================================================
    task test_1_basic_write_read();
        logic [WIDTH-1:0] read_val;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Basic Write and Read", test_num);
        $display("================================================================================");
        
        write_data(8'hAA);
        write_data(8'h55);
        write_data(8'hF0);
        write_data(8'h0F);
        
        repeat(10) @(posedge rd_clk);
        
        read_data(read_val);
        read_data(read_val);
        read_data(read_val);
        read_data(read_val);
        
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 2: Fill and Empty FIFO
    //==========================================================================
    task test_2_fill_empty();
        logic [WIDTH-1:0] read_val;
        int i;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Fill and Empty FIFO", test_num);
        $display("================================================================================");
        
        $display("Filling FIFO with %0d entries...", DEPTH);
        for (i = 0; i < DEPTH; i = i + 1) begin
            write_data(i[WIDTH-1:0]);
        end
        
        repeat(10) @(posedge rd_clk);
        
        $display("Emptying FIFO...");
        for (i = 0; i < DEPTH; i = i + 1) begin
            read_data(read_val);
        end
        
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 3: Full Flag Test
    //==========================================================================
    task test_3_full_flag();
        int i;
        logic [WIDTH-1:0] dummy;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Full Flag Test", test_num);
        $display("================================================================================");
        
        write_queue.delete();
        read_queue.delete();
        
        $display("Writing until FIFO is full...");
        for (i = 0; i < DEPTH + 5; i = i + 1) begin
            write_data(8'h10 + i[7:0]);
            if (fifo_full) begin
                $display("FIFO is FULL at write #%0d", i);
                break;
            end
        end
        
        $display("Attempting to write when full...");
        write_data(8'hFF);
        
        if (fifo_full) begin
            $display("PASS: Full flag is working correctly");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL: Full flag not asserted");
            error_count = error_count + 1;
        end
        
        repeat(10) @(posedge rd_clk);
        for (i = 0; i < DEPTH; i = i + 1) begin
            read_data(dummy);
        end
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 4: Empty Flag Test
    //==========================================================================
    task test_4_empty_flag();
        logic [WIDTH-1:0] read_val;
        int i;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Empty Flag Test", test_num);
        $display("================================================================================");
        
        write_queue.delete();
        read_queue.delete();
        
        for (i = 0; i < 5; i = i + 1) begin
            write_data(8'h20 + i[7:0]);
        end
        
        repeat(10) @(posedge rd_clk);
        
        $display("Reading until FIFO is empty...");
        for (i = 0; i < 10; i = i + 1) begin
            read_data(read_val);
            if (fifo_empty) begin
                $display("FIFO is EMPTY at read #%0d", i);
                break;
            end
        end
        
        $display("Attempting to read when empty...");
        read_data(read_val);
        
        if (fifo_empty) begin
            $display("PASS: Empty flag is working correctly");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL: Empty flag not asserted");
            error_count = error_count + 1;
        end
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 5: Wrap Around Test
    //==========================================================================
    task test_5_wrap_around();
        logic [WIDTH-1:0] read_val;
        int i, j;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Wrap Around Test", test_num);
        $display("================================================================================");
        
        for (j = 0; j < 3; j = j + 1) begin
            $display("Cycle %0d:", j+1);
            
            for (i = 0; i < DEPTH; i = i + 1) begin
                write_data(8'h30 + i[7:0] + (j * 16));
            end
            
            repeat(10) @(posedge rd_clk);
            
            for (i = 0; i < DEPTH; i = i + 1) begin
                read_data(read_val);
            end
            
            
        end
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 6: Random Write and Read
    //==========================================================================
    task test_6_random_write_read();
        logic [WIDTH-1:0] read_val;
        int i, num_ops;
        int write_count, read_count;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Random Write and Read", test_num);
        $display("================================================================================");
        
        write_count = 0;
        read_count = 0;
        num_ops = 50;
        
        fork
            begin
                for (i = 0; i < num_ops; i = i + 1) begin
                    if ($urandom_range(0, 1) == 1) begin
                        write_data($urandom_range(0, 255));
                        write_count = write_count + 1;
                    end
                    repeat($urandom_range(1, 3)) @(posedge wr_clk);
                end
            end
            
            begin
                repeat(20) @(posedge rd_clk);
                for (i = 0; i < num_ops; i = i + 1) begin
                    if ($urandom_range(0, 1) == 1 && !fifo_empty) begin
                        read_data(read_val);
                        read_count = read_count + 1;
                    end
                    repeat($urandom_range(1, 3)) @(posedge rd_clk);
                end
            end
        join
        
        repeat(20) @(posedge rd_clk);
        while (!fifo_empty) begin
            read_data(read_val);
            read_count = read_count + 1;
        end
        
        $display("Write Count: %0d, Read Count: %0d", write_count, read_count);
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 7: Back-to-Back Operations
    //==========================================================================
    task test_7_back_to_back();
        logic [WIDTH-1:0] read_val;
        int i;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Back-to-Back Operations", test_num);
        $display("================================================================================");
        
        $display("Back-to-back writes...");
        for (i = 0; i < 8; i = i + 1) begin
            write_data(8'h40 + i[7:0]);
        end
        
        repeat(15) @(posedge rd_clk);
        
        $display("Back-to-back reads...");
        for (i = 0; i < 8; i = i + 1) begin
            read_data(read_val);
        end
        
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 8: Fast Write, Slow Read
    //==========================================================================
    task test_8_fast_write_slow_read();
        logic [WIDTH-1:0] read_val;
        int i;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Fast Write, Slow Read", test_num);
        $display("================================================================================");
        
        fork
            begin
                for (i = 0; i < 12; i = i + 1) begin
                    write_data(8'h50 + i[7:0]);
                end
            end
            
            begin
                repeat(30) @(posedge rd_clk);
                for (i = 0; i < 12; i = i + 1) begin
                    read_data(read_val);
                    repeat(2) @(posedge rd_clk);
                end
            end
        join
        
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 9: Slow Write, Fast Read
    //==========================================================================
    task test_9_slow_write_fast_read();
        logic [WIDTH-1:0] read_val;
        int i;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Slow Write, Fast Read", test_num);
        $display("================================================================================");
        
        fork
            begin
                for (i = 0; i < 10; i = i + 1) begin
                    write_data(8'h60 + i[7:0]);
                    repeat(3) @(posedge wr_clk);
                end
            end
            
            begin
                repeat(50) @(posedge rd_clk);
                for (i = 0; i < 10; i = i + 1) begin
                    if (!fifo_empty) read_data(read_val);
                end
            end
        join
        
        repeat(10) @(posedge rd_clk);
        while (!fifo_empty) read_data(read_val);
        
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 10: Burst Operations
    //==========================================================================
    task test_10_burst_operations();
        logic [WIDTH-1:0] read_val;
        int i, j;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Burst Operations", test_num);
        $display("================================================================================");
        
        for (j = 0; j < 3; j = j + 1) begin
            $display("Burst %0d:", j+1);
            
            for (i = 0; i < 8; i = i + 1) begin
                write_data(8'h70 + i[7:0] + (j * 8));
            end
            
            repeat(20) @(posedge rd_clk);
            
            for (i = 0; i < 8; i = i + 1) begin
                read_data(read_val);
            end
        end
        
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 11: Corner Cases
    //==========================================================================
    task test_11_corner_cases();
        logic [WIDTH-1:0] read_val;
        int i;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Corner Cases", test_num);
        $display("================================================================================");
        
        $display("Testing special data patterns...");
        write_data(8'h00);
        write_data(8'hFF);
        write_data(8'hAA);
        write_data(8'h55);
        write_data(8'hF0);
        write_data(8'h0F);
        
        repeat(15) @(posedge rd_clk);
        
        for (i = 0; i < 6; i = i + 1) begin
            read_data(read_val);
        end
        
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 12: Stress Test
    //==========================================================================
    task test_12_stress_test();
        logic [WIDTH-1:0] read_val;
        int i;
        int total_writes, total_reads;
        
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Stress Test", test_num);
        $display("================================================================================");
        
        total_writes = 0;
        total_reads = 0;
        
        fork
            begin
                for (i = 0; i < 100; i = i + 1) begin
                    if (!fifo_full) begin
                        write_data($urandom);
                        total_writes = total_writes + 1;
                    end
                    if ($urandom_range(0, 3) > 0) @(posedge wr_clk);
                end
            end
            
            begin
                repeat(50) @(posedge rd_clk);
                for (i = 0; i < 100; i = i + 1) begin
                    if (!fifo_empty) begin
                        read_data(read_val);
                        total_reads = total_reads + 1;
                    end
                    if ($urandom_range(0, 3) > 0) @(posedge rd_clk);
                end
            end
        join
        
        repeat(50) @(posedge rd_clk);
        while (!fifo_empty) begin
            read_data(read_val);
            total_reads = total_reads + 1;
        end
        
        $display("Total Writes: %0d, Total Reads: %0d", total_writes, total_reads);
        verify_data();
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Test 13: Almost-Full / Almost-Empty Flags (default thresholds)
    //==========================================================================
    task test_13_almost_flags();
        int i;
        logic [WIDTH-1:0] read_val;
        bit saw_almost_full;
        bit saw_almost_empty;

        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Almost-Full / Almost-Empty Flags (thresholds: AF>=%0d, AE<=%0d)",
                  test_num, DEPTH - 2, 2);
        $display("================================================================================");

        write_queue.delete();
        read_queue.delete();
        saw_almost_full  = 0;
        saw_almost_empty = 0;

        $display("Filling FIFO, watching for fifo_almost_full before full...");
        for (i = 0; i < DEPTH; i = i + 1) begin
            write_data(8'hA0 + i[7:0]);
            if (fifo_almost_full) saw_almost_full = 1;
        end

        if (saw_almost_full) begin
            $display("PASS: fifo_almost_full asserted before FIFO became full");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL: fifo_almost_full never asserted while filling");
            error_count = error_count + 1;
        end

        repeat(10) @(posedge rd_clk);

        $display("Draining FIFO, watching for fifo_almost_empty before empty...");
        for (i = 0; i < DEPTH; i = i + 1) begin
            read_data(read_val);
            if (fifo_almost_empty) saw_almost_empty = 1;
        end

        if (saw_almost_empty) begin
            $display("PASS: fifo_almost_empty asserted before FIFO became empty");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL: fifo_almost_empty never asserted while draining");
            error_count = error_count + 1;
        end

        verify_data();
        $display("================================================================================\n");
    endtask

    //==========================================================================
    // Test 14: Reset While FIFO Contains Data
    //==========================================================================
    task test_14_reset_with_data_present();
        int i;

        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Reset While FIFO Contains Data", test_num);
        $display("================================================================================");

        write_queue.delete();
        read_queue.delete();

        $display("Writing %0d entries before mid-test reset...", DEPTH/2);
        for (i = 0; i < DEPTH/2; i = i + 1) begin
            write_data(8'hB0 + i[7:0]);
        end

        $display("Occupancy before reset: fifo_full=%0b fifo_empty=%0b", fifo_full, fifo_empty);
        $display("Asserting reset with data still resident in the FIFO...");
        wr_rst_n = 0;
        rd_rst_n = 0;
        wr_req = 0;
        rd_req = 0;
        repeat(5) @(posedge wr_clk);
        repeat(5) @(posedge rd_clk);
        wr_rst_n = 1;
        rd_rst_n = 1;
        repeat(5) @(posedge wr_clk);
        repeat(5) @(posedge rd_clk);

        if (!fifo_full && fifo_empty) begin
            $display("PASS: FIFO correctly reports empty/not-full after reset, stale data discarded");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL: FIFO flags inconsistent after reset (fifo_full=%0b fifo_empty=%0b)", fifo_full, fifo_empty);
            error_count = error_count + 1;
        end

        // Stale entries are intentionally discarded by reset -- clear the
        // reference queues so verify_data() in later tests isn't polluted.
        write_queue.delete();
        read_queue.delete();
        sb = new();

        $display("================================================================================\n");
    endtask

    //==========================================================================
    // Test 15: Independent Assertion/Deassertion of Read/Write Resets
    //==========================================================================
    task test_15_independent_domain_reset();
        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Independent Read/Write Domain Reset", test_num);
        $display("================================================================================");

        write_queue.delete();
        read_queue.delete();
        sb = new();

        $display("Asserting wr_rst_n only, leaving rd_rst_n high...");
        wr_rst_n = 0;
        repeat(5) @(posedge wr_clk);
        wr_rst_n = 1;
        repeat(5) @(posedge wr_clk);
        repeat(5) @(posedge rd_clk);

        if (!fifo_full) begin
            $display("PASS: write domain recovers cleanly from an isolated wr_rst_n pulse");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL: fifo_full unexpectedly set after isolated write-domain reset");
            error_count = error_count + 1;
        end

        $display("Asserting rd_rst_n only, leaving wr_rst_n high...");
        rd_rst_n = 0;
        repeat(5) @(posedge rd_clk);
        rd_rst_n = 1;
        repeat(5) @(posedge rd_clk);
        repeat(5) @(posedge wr_clk);

        if (fifo_empty) begin
            $display("PASS: read domain recovers cleanly from an isolated rd_rst_n pulse");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL: fifo_empty unexpectedly clear after isolated read-domain reset");
            error_count = error_count + 1;
        end

        $display("================================================================================\n");
    endtask

    //==========================================================================
    // Test 16: Reset One Domain While the Other Keeps Running
    //==========================================================================
    task test_16_reset_while_other_domain_running();
        int i;

        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Reset One Domain While the Other Continues Running", test_num);
        $display("================================================================================");

        write_queue.delete();
        read_queue.delete();
        sb = new();

        $display("Writing a few entries, then pulsing wr_rst_n while rd_clk keeps free-running...");
        for (i = 0; i < 4; i = i + 1) begin
            write_data(8'hC0 + i[7:0]);
        end

        fork
            begin
                wr_rst_n = 0;
                repeat(6) @(posedge wr_clk);
                wr_rst_n = 1;
            end
            begin
                // rd_clk domain intentionally left running unreset throughout
                repeat(12) @(posedge rd_clk);
            end
        join

        repeat(5) @(posedge wr_clk);

        if (!fifo_full) begin
            $display("PASS: write domain came out of an isolated reset cleanly while rd_clk kept running");
            pass_count = pass_count + 1;
        end else begin
            $display("FAIL: unexpected fifo_full state after asymmetric domain reset");
            error_count = error_count + 1;
        end

        write_queue.delete();
        read_queue.delete();
        sb = new();

        $display("================================================================================\n");
    endtask

    //==========================================================================
    // Test 17: Simultaneous Read/Write Around the Full Boundary
    //==========================================================================
    task test_17_simultaneous_rw_full_boundary();
        int i;
        logic [WIDTH-1:0] read_val;

        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Simultaneous Read/Write Around the Full Boundary", test_num);
        $display("================================================================================");

        write_queue.delete();
        read_queue.delete();
        sb = new();

        $display("Filling to DEPTH-1, then issuing overlapping write+read right at the boundary...");
        for (i = 0; i < DEPTH - 1; i = i + 1) begin
            write_data(8'hD0 + i[7:0]);
        end

        fork
            write_data(8'hDE);                 // pushes FIFO to exactly full
            begin
                repeat(6) @(posedge rd_clk);
                read_data(read_val);           // concurrent read while write lands
            end
        join

        repeat(10) @(posedge rd_clk);
        while (!fifo_empty) read_data(read_val);

        verify_data();
        $display("================================================================================\n");
    endtask

    //==========================================================================
    // Test 18: Simultaneous Read/Write Around the Empty Boundary
    //==========================================================================
    task test_18_simultaneous_rw_empty_boundary();
        logic [WIDTH-1:0] read_val;

        test_num = test_num + 1;
        $display("\n================================================================================");
        $display("TEST %0d: Simultaneous Read/Write Around the Empty Boundary", test_num);
        $display("================================================================================");

        write_queue.delete();
        read_queue.delete();
        sb = new();

        $display("Writing a single entry, then racing a read against a write right at the empty boundary...");
        fork
            begin
                write_data(8'hE0);
                write_data(8'hE1);
            end
            begin
                repeat(4) @(posedge rd_clk);
                read_data(read_val);           // drains FIFO to (near) empty
            end
        join

        repeat(10) @(posedge rd_clk);
        while (!fifo_empty) read_data(read_val);

        verify_data();
        $display("================================================================================\n");
    endtask

    //==========================================================================
    // Final Report
    //==========================================================================
    task final_report();
        $display("\n");
        $display("================================================================================");
        $display("                        FINAL TEST REPORT");
        $display("================================================================================");
        $display("Total Tests:    %0d", test_num);
        $display("Tests Passed:   %0d", pass_count);
        $display("Tests Failed:   %0d", error_count);
        $display("--------------------------------------------------------------------------------");
        sb.report();
        $display("================================================================================");
        
        if (error_count == 0) begin
            $display("                    *** ALL TESTS PASSED ***");
        end else begin
            $display("                    *** SOME TESTS FAILED ***");
        end
        
        $display("================================================================================\n");
    endtask
    
    //==========================================================================
    // Timeout Watchdog
    //==========================================================================
    initial begin
        #50ms;
        $display("\n*** ERROR: Simulation timeout! ***\n");
        $finish;
    end

endmodule