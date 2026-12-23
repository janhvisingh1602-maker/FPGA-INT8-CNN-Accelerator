// =============================================================================
// tb_activation_unit.v -- Vivado XSim Testbench
// Fixed: uses #1 after posedge for correct signal timing
// =============================================================================
`timescale 1ns/1ps

module tb_activation_unit;

    parameter IN_W   = 32;
    parameter OUT_W  = 8;
    parameter FRAC_W = 8;

    reg              clk;
    reg              rst_n;
    reg  [IN_W-1:0]  data_in;
    reg              valid_in;
    reg  [1:0]       act_mode;
    reg  [4:0]       shift_scale;
    wire [OUT_W-1:0] data_out;
    wire             valid_out;

    localparam MODE_RELU   = 2'b00;
    localparam MODE_LINEAR = 2'b10;

    activation_unit #(
        .IN_W(IN_W), .OUT_W(OUT_W), .FRAC_W(FRAC_W)
    ) u_dut (
        .clk(clk), .rst_n(rst_n),
        .data_in(data_in), .valid_in(valid_in),
        .act_mode(act_mode), .shift_scale(shift_scale),
        .data_out(data_out), .valid_out(valid_out)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    integer pass_count = 0;
    integer fail_count = 0;
    integer k;

    task do_reset;
        begin
            rst_n=0; data_in=0; valid_in=0;
            act_mode=MODE_RELU; shift_scale=0;
            repeat(6) @(posedge clk); #1;
            rst_n=1;
            repeat(3) @(posedge clk); #1;
        end
    endtask

    // Send one value, wait 4 cycles for 2-stage pipeline to flush
    task send_val;
        input [IN_W-1:0] val;
        input [1:0]      mode;
        input [4:0]      shift;
        begin
            @(posedge clk); #1;
            data_in     = val;
            valid_in    = 1;
            act_mode    = mode;
            shift_scale = shift;
            @(posedge clk); #1;
            valid_in = 0;
            // Wait 4 cycles for pipeline to produce output
            repeat(4) @(posedge clk); #1;
        end
    endtask

    task check;
        input [OUT_W-1:0] expected;
        input [200:0]     tname;
        begin
            if (data_out === expected) begin
                $display("[PASS] %-35s out=%0d (0x%02h)  expected=%0d",
                         tname, data_out, data_out, expected);
                pass_count = pass_count + 1;
            end else begin
                $display("[FAIL] %-35s out=%0d (0x%02h)  expected=%0d",
                         tname, data_out, data_out, expected);
                fail_count = fail_count + 1;
            end
        end
    endtask

    initial begin
        $display("=================================================");
        $display("  Activation Unit Testbench - Vivado XSim");
        $display("  Tests: ReLU, Linear, Shift, Saturation");
        $display("=================================================");

        do_reset;

        // TEST 1: ReLU, in=256, shift=0 -> 256>255 -> saturate=255
        $display("\n[TEST 1] ReLU in=256 shift=0 -> saturate to 255");
        send_val(32'd256, MODE_RELU, 5'd0);
        check(8'd255, "TEST1_relu_saturate");

        // TEST 2: ReLU, in=-10 (0xFFFFFFF6), shift=0 -> clip to 0
        $display("\n[TEST 2] ReLU in=-10 shift=0 -> clip to 0");
        send_val(32'hFFFFFFF6, MODE_RELU, 5'd0);
        check(8'd0, "TEST2_relu_negative");

        // TEST 3: ReLU, in=2048, shift=8 -> 2048>>8=8
        $display("\n[TEST 3] ReLU in=2048 shift=8 -> 2048>>8=8");
        send_val(32'd2048, MODE_RELU, 5'd8);
        check(8'd8, "TEST3_relu_shift8");

        // TEST 4: ReLU, in=1024, shift=4 -> 1024>>4=64
        $display("\n[TEST 4] ReLU in=1024 shift=4 -> 1024>>4=64");
        send_val(32'd1024, MODE_RELU, 5'd4);
        check(8'd64, "TEST4_relu_shift4");

        // TEST 5: Linear, in=100, shift=0 -> 100
        $display("\n[TEST 5] Linear in=100 shift=0 -> 100");
        send_val(32'd100, MODE_LINEAR, 5'd0);
        check(8'd100, "TEST5_linear_100");

        // TEST 6: Linear, in=1000, shift=0 -> saturate=255
        $display("\n[TEST 6] Linear in=1000 shift=0 -> saturate to 255");
        send_val(32'd1000, MODE_LINEAR, 5'd0);
        check(8'd255, "TEST6_linear_saturate");

        // TEST 7: ReLU, in=0, shift=0 -> 0
        $display("\n[TEST 7] ReLU in=0 shift=0 -> 0");
        send_val(32'd0, MODE_RELU, 5'd0);
        check(8'd0, "TEST7_relu_zero");

        // TEST 8: ReLU, in=255, shift=0 -> 255
        $display("\n[TEST 8] ReLU in=255 shift=0 -> 255");
        send_val(32'd255, MODE_RELU, 5'd0);
        check(8'd255, "TEST8_relu_boundary");

        $display("\n=================================================");
        $display("  RESULTS: %0d PASSED,  %0d FAILED", pass_count, fail_count);
        if (fail_count == 0) begin
            $display("  *** ALL TESTS PASSED ***");
            $display("  ReLU verified: clips negatives, passes positive");
            $display("  Shift verified: INT32->INT8 requantization");
            $display("  Saturation: values >255 clamped to 255");
            $display("  Linear mode: passthrough without clipping");
        end else
            $display("  *** %0d FAILED ***", fail_count);
        $display("=================================================");
        $finish;
    end

    initial begin
        #50000;
        $display("[TIMEOUT] 50us");
        $finish;
    end

endmodule
