// =============================================================================
// Module  : mac_pe
// Project : Energy-Efficient FPGA CNN Accelerator
// Author  : M.Tech Project
`timescale 1ns/1ps
// Description:
//   Multiply-Accumulate Processing Element with:
//     - Zero-skipping: if either operand is zero, MAC is bypassed (no switching)
//     - Operand isolation: input registers are clock-gated when skipping
//     - INT8 signed weight x INT8 unsigned activation -> INT32 accumulator
//     - Configurable accumulate depth via ACCUM_DEPTH parameter
//     - Valid/ready handshake
// =============================================================================

module mac_pe #(
    parameter DATA_W   = 8,          // activation width (unsigned INT8)
    parameter WEIGHT_W = 8,          // weight width     (signed   INT8)
    parameter ACCUM_W  = 32,         // accumulator width
    parameter ACCUM_DEPTH = 9        // number of MACs per output (e.g. 3x3)
)(
    input  wire                  clk,
    input  wire                  rst_n,

    // Input activation (unsigned INT8)
    input  wire [DATA_W-1:0]     act_in,
    // Input weight (signed INT8)
    input  wire [WEIGHT_W-1:0]   wt_in,
    // Bias (signed INT32), loaded once per output pixel
    input  wire [ACCUM_W-1:0]    bias_in,
    // Control
    input  wire                  valid_in,    // input data valid
    input  wire                  load_bias,   // load bias into accumulator
    input  wire                  acc_clear,   // synchronous clear of accumulator
    output wire                  ready_out,   // PE is ready to accept input

    // Output
    output reg  [ACCUM_W-1:0]    acc_out,     // accumulated result
    output reg                   valid_out    // output valid
);

// ---------------------------------------------------------------------------
// Internal signals
// ---------------------------------------------------------------------------
wire zero_skip;           // asserted when either operand is zero
wire [DATA_W-1:0]     act_gated;
wire [WEIGHT_W-1:0]   wt_gated;
wire signed [ACCUM_W-1:0] product;

reg [$clog2(ACCUM_DEPTH+1)-1:0] acc_count;
reg busy;

// ---------------------------------------------------------------------------
// Zero-skip detection
// Operand isolation: gate inputs to zero when skipping to prevent
// unnecessary switching activity (saves dynamic power)
// ---------------------------------------------------------------------------
assign zero_skip = (act_in == {DATA_W{1'b0}}) | (wt_in == {WEIGHT_W{1'b0}});

// Clock-gated operand isolation using AND-masking
// In real FPGA flow, synthesis tool maps this to LUT-based gating
assign act_gated = zero_skip ? {DATA_W{1'b0}}    : act_in;
assign wt_gated  = zero_skip ? {WEIGHT_W{1'b0}}  : wt_in;

// ---------------------------------------------------------------------------
// Signed multiplication: unsigned act x signed weight
// Sign-extend act_in to ACCUM_W signed before multiply
// ---------------------------------------------------------------------------
assign product = $signed({{(ACCUM_W-DATA_W){1'b0}}, act_gated}) *
                 $signed({{(ACCUM_W-WEIGHT_W){wt_gated[WEIGHT_W-1]}}, wt_gated});

// ---------------------------------------------------------------------------
// Accumulator with bias load and zero-skip bypass
// ---------------------------------------------------------------------------
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        acc_out   <= {ACCUM_W{1'b0}};
        valid_out <= 1'b0;
        acc_count <= {($clog2(ACCUM_DEPTH+1)){1'b0}};
        busy      <= 1'b0;
    end else begin
        valid_out <= 1'b0;

        if (acc_clear) begin
            acc_out   <= {ACCUM_W{1'b0}};
            acc_count <= {($clog2(ACCUM_DEPTH+1)){1'b0}};
            busy      <= 1'b0;
        end else if (load_bias) begin
            // Load bias as initial accumulator value
            acc_out   <= bias_in;
            acc_count <= {($clog2(ACCUM_DEPTH+1)){1'b0}};
            busy      <= 1'b1;
        end else if (valid_in && busy) begin
            if (!zero_skip) begin
                // Normal MAC: accumulate product
                acc_out <= acc_out + product;
            end
            // When zero_skip: accumulator unchanged -> no switching, saves energy

            acc_count <= acc_count + 1'b1;

            if (acc_count == (ACCUM_DEPTH - 1)) begin
                valid_out <= 1'b1;
                busy      <= 1'b0;
                acc_count <= {($clog2(ACCUM_DEPTH+1)){1'b0}};
            end
        end
    end
end

// PE is ready when not busy or just completed
assign ready_out = !busy;

// ---------------------------------------------------------------------------
// Assertions (synthesizable guards - full SVA in tb/sva/)
// ---------------------------------------------------------------------------
// synthesis translate_off
always @(posedge clk) begin
    if (valid_in && !busy)
        $display("[MAC_PE WARNING] valid_in asserted but PE not busy at time %0t", $time);
end
// synthesis translate_on

endmodule
