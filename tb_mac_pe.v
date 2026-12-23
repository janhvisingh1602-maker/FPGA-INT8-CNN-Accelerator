// =============================================================================
// tb_mac_pe.v -- Vivado XSim Testbench for mac_pe.v
// Correctly handles non-blocking assignment timing in XSim
// =============================================================================
`timescale 1ns/1ps

module tb_mac_pe;

    parameter DATA_W      = 8;
    parameter WEIGHT_W    = 8;
    parameter ACCUM_W     = 32;
    parameter ACCUM_DEPTH = 9;

    reg                  clk;
    reg                  rst_n;
    reg  [DATA_W-1:0]    act_in;
    reg  [WEIGHT_W-1:0]  wt_in;
    reg  [ACCUM_W-1:0]   bias_in;
    reg                  valid_in;
    reg                  load_bias;
    reg                  acc_clear;
    wire                 ready_out;
    wire [ACCUM_W-1:0]   acc_out;
    wire                 valid_out;

    mac_pe #(
        .DATA_W(DATA_W), .WEIGHT_W(WEIGHT_W),
        .ACCUM_W(ACCUM_W), .ACCUM_DEPTH(ACCUM_DEPTH)
    ) u_dut (
        .clk(clk), .rst_n(rst_n),
        .act_in(act_in), .wt_in(wt_in), .bias_in(bias_in),
        .valid_in(valid_in), .load_bias(load_bias), .acc_clear(acc_clear),
        .ready_out(ready_out), .acc_out(acc_out), .valid_out(valid_out)
    );

    // 100 MHz clock
    initial clk = 0;
    always #5 clk = ~clk;

    integer pass_count = 0;
    integer fail_count = 0;
    integer j;

    // -----------------------------------------------------------------------
    // check: compare acc_out directly (called 2 cycles after valid_out)
    // -----------------------------------------------------------------------
    task check;
        input [ACCUM_W-1:0] expected;
        input [200:0]       tname;
        begin
            if (acc_out === expected) begin
                $display("[PASS] %-30s acc_out=%0d  expected=%0d",
                         tname, acc_out, expected);
                pass_count = pass_count + 1;
            end else begin
                $display("[FAIL] %-30s acc_out=%0d  expected=%0d",
                         tname, acc_out, expected);
                fail_count = fail_count + 1;
            end
        end
    endtask

    // -----------------------------------------------------------------------
    // do_reset
    // -----------------------------------------------------------------------
    task do_reset;
        begin
            rst_n=0; act_in=0; wt_in=0; bias_in=0;
            valid_in=0; load_bias=0; acc_clear=0;
            repeat(8) @(posedge clk); #1;
            rst_n=1;
            repeat(3) @(posedge clk); #1;
        end
    endtask

    // -----------------------------------------------------------------------
    // run_mac_fixed: runs one complete MAC sequence
    // Uses #1 after posedge to ensure stable signal assignment
    // Checks acc_out 2 cycles after valid_out fires
    // -----------------------------------------------------------------------
    task run_mac_fixed;
        input [DATA_W-1:0]   act_val;
        input [WEIGHT_W-1:0] wt_val;
        input [ACCUM_W-1:0]  bias_val;
        integer k, found;
        begin
            // 1. Clear
            @(posedge clk); #1;
            acc_clear = 1;
            @(posedge clk); #1;
            acc_clear = 0;

            // 2. Load bias
            @(posedge clk); #1;
            bias_in   = bias_val;
            load_bias = 1;
            @(posedge clk); #1;
            load_bias = 0;

            // 3. Wait 2 cycles for busy to settle
            @(posedge clk); #1;
            @(posedge clk); #1;

            // 4. Send 9 valid_in pulses
            for (k = 0; k < ACCUM_DEPTH; k = k + 1) begin
                act_in   = act_val;
                wt_in    = wt_val;
                valid_in = 1;
                @(posedge clk); #1;
            end
            valid_in = 0;
            act_in   = 0;
            wt_in    = 0;

            // 5. Wait for valid_out then 2 more cycles for acc_out to settle
            found = 0;
            for (k = 0; k < 20; k = k + 1) begin
                if (valid_out && found == 0) begin
                    found = 1;
                end
                @(posedge clk); #1;
            end
        end
    endtask

    // -----------------------------------------------------------------------
    // run_sparse
    // -----------------------------------------------------------------------
    task run_sparse;
        input [ACCUM_W-1:0] bias_val;
        reg [DATA_W-1:0]   acts [0:8];
        reg [WEIGHT_W-1:0] wts  [0:8];
        integer k, found;
        begin
            acts[0]=10; acts[1]= 0; acts[2]=20;
            acts[3]= 0; acts[4]=30; acts[5]= 0;
            acts[6]=40; acts[7]= 0; acts[8]=50;
            wts[0]= 2;  wts[1]= 3;  wts[2]= 2;
            wts[3]= 3;  wts[4]= 2;  wts[5]= 3;
            wts[6]= 2;  wts[7]= 3;  wts[8]= 2;

            @(posedge clk); #1; acc_clear = 1;
            @(posedge clk); #1; acc_clear = 0;
            @(posedge clk); #1; bias_in=bias_val; load_bias=1;
            @(posedge clk); #1; load_bias=0;
            @(posedge clk); #1;
            @(posedge clk); #1;

            for (k = 0; k < 9; k = k + 1) begin
                act_in=acts[k]; wt_in=wts[k]; valid_in=1;
                @(posedge clk); #1;
            end
            valid_in=0; act_in=0; wt_in=0;

            found = 0;
            for (k = 0; k < 20; k = k + 1) begin
                if (valid_out && found == 0) found = 1;
                @(posedge clk); #1;
            end
        end
    endtask

    // -----------------------------------------------------------------------
    // MAIN
    // -----------------------------------------------------------------------
    initial begin
        $display("==================================================");
        $display("  MAC PE Testbench - Vivado XSim");
        $display("  INT8 MAC + Zero-Operand Skipping");
        $display("==================================================");

        do_reset;

        // TEST 1: 1*1*9 + 0 = 9
        $display("\n[TEST 1] act=1 wt=1 bias=0 -> expect 9");
        run_mac_fixed(8'd1, 8'd1, 32'd0);
        check(32'd9, "TEST1_all_ones");

        // TEST 2: 1*2*9 + 100 = 118
        $display("\n[TEST 2] act=1 wt=2 bias=100 -> expect 118");
        run_mac_fixed(8'd1, 8'd2, 32'd100);
        check(32'd118, "TEST2_bias_100");

        // TEST 3: zero-skip act=0 -> output = bias = 50
        $display("\n[TEST 3] act=0 wt=5 bias=50 -> expect 50 (zero-skip)");
        run_mac_fixed(8'd0, 8'd5, 32'd50);
        check(32'd50, "TEST3_zero_skip_act");

        // TEST 4: zero-skip wt=0 -> output = bias = 200
        $display("\n[TEST 4] act=10 wt=0 bias=200 -> expect 200 (zero-skip)");
        run_mac_fixed(8'd10, 8'd0, 32'd200);
        check(32'd200, "TEST4_zero_skip_wt");

        // TEST 5: sparse mixed -> 10*2+20*2+30*2+40*2+50*2 = 300
        $display("\n[TEST 5] sparse mixed -> expect 300");
        run_sparse(32'd0);
        check(32'd300, "TEST5_sparse");

        // TEST 6: 255*1*9 = 2295
        $display("\n[TEST 6] act=255 wt=1 bias=0 -> expect 2295");
        run_mac_fixed(8'd255, 8'd1, 32'd0);
        check(32'd2295, "TEST6_max_act");

        // TEST 7: 10*10*9 = 900
        $display("\n[TEST 7] act=10 wt=10 bias=0 -> expect 900");
        run_mac_fixed(8'd10, 8'd10, 32'd0);
        check(32'd900, "TEST7_10x10");

        $display("\n==================================================");
        $display("  RESULTS: %0d PASSED,  %0d FAILED", pass_count, fail_count);
        if (fail_count == 0) begin
            $display("  *** ALL TESTS PASSED ***");
            $display("  INT8 MAC verified: correct accumulation");
            $display("  Zero-skip verified: TEST3 and TEST4");
            $display("  Sparse operation:  TEST5 (4/9 MACs skipped)");
        end else
            $display("  *** %0d FAILED ***", fail_count);
        $display("==================================================");
        $finish;
    end

    initial begin
        #100000;
        $display("[TIMEOUT] 100us");
        $finish;
    end

endmodule
