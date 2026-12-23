`timescale 1ns/1ps
// =============================================================================
// Module  : pe_array_4x4
// Project : Energy-Efficient FPGA CNN Accelerator
// Description:
//   4x4 array of MAC PEs operating in parallel.
//   - Processes 4 output channels simultaneously (column dimension)
//   - Processes 4 input channel groups simultaneously (row dimension)
//   - Each PE computes one partial sum for one output channel
//   - All PEs share the same activation input (broadcast)
//   - Each PE has its own weight input (from weight buffer)
//   - Partial sums across rows are tree-reduced for each output channel
// =============================================================================

module pe_array_4x4 #(
    parameter DATA_W     = 8,
    parameter WEIGHT_W   = 8,
    parameter ACCUM_W    = 32,
    parameter ACCUM_DEPTH = 9,     // 3x3 kernel
    parameter NUM_ROWS   = 4,      // parallel input channels
    parameter NUM_COLS   = 4       // parallel output channels
)(
    input  wire                          clk,
    input  wire                          rst_n,

    // Activation input: broadcast to all PEs in a row
    // [NUM_ROWS][DATA_W]
    input  wire [NUM_ROWS*DATA_W-1:0]    act_in,

    // Weight input: unique per PE [NUM_ROWS][NUM_COLS][WEIGHT_W]
    input  wire [NUM_ROWS*NUM_COLS*WEIGHT_W-1:0] wt_in,

    // Bias: one per output channel [NUM_COLS][ACCUM_W]
    input  wire [NUM_COLS*ACCUM_W-1:0]   bias_in,

    // Control (broadcast to all PEs)
    input  wire                          valid_in,
    input  wire                          load_bias,
    input  wire                          acc_clear,

    // Output: one accumulated result per output channel
    output wire [NUM_COLS*ACCUM_W-1:0]   acc_out,
    output wire [NUM_COLS-1:0]           valid_out,
    output wire                          all_ready
);

// ---------------------------------------------------------------------------
// PE output wires: [row][col]
// ---------------------------------------------------------------------------
wire [ACCUM_W-1:0]  pe_acc  [0:NUM_ROWS-1][0:NUM_COLS-1];
wire                pe_valid[0:NUM_ROWS-1][0:NUM_COLS-1];
wire                pe_ready[0:NUM_ROWS-1][0:NUM_COLS-1];

// ---------------------------------------------------------------------------
// Generate 4x4 PE array
// ---------------------------------------------------------------------------
genvar r, c;
generate
    for (r = 0; r < NUM_ROWS; r = r + 1) begin : gen_row
        for (c = 0; c < NUM_COLS; c = c + 1) begin : gen_col
            mac_pe #(
                .DATA_W      (DATA_W),
                .WEIGHT_W    (WEIGHT_W),
                .ACCUM_W     (ACCUM_W),
                .ACCUM_DEPTH (ACCUM_DEPTH)
            ) u_pe (
                .clk       (clk),
                .rst_n     (rst_n),
                .act_in    (act_in[(r+1)*DATA_W-1 : r*DATA_W]),
                .wt_in     (wt_in[((r*NUM_COLS+c)+1)*WEIGHT_W-1 : (r*NUM_COLS+c)*WEIGHT_W]),
                .bias_in   (bias_in[(c+1)*ACCUM_W-1 : c*ACCUM_W]),
                .valid_in  (valid_in),
                .load_bias (load_bias),
                .acc_clear (acc_clear),
                .ready_out (pe_ready[r][c]),
                .acc_out   (pe_acc[r][c]),
                .valid_out (pe_valid[r][c])
            );
        end
    end
endgenerate

// ---------------------------------------------------------------------------
// Partial sum reduction tree per output channel (across rows)
// Row outputs are summed to give one result per output channel
// ---------------------------------------------------------------------------
wire signed [ACCUM_W-1:0] partial_sum [0:NUM_COLS-1];

genvar cc;
generate
    for (cc = 0; cc < NUM_COLS; cc = cc + 1) begin : gen_reduce
        // 4-input adder tree (2 levels)
        wire signed [ACCUM_W-1:0] s0, s1;
        assign s0 = $signed(pe_acc[0][cc]) + $signed(pe_acc[1][cc]);
        assign s1 = $signed(pe_acc[2][cc]) + $signed(pe_acc[3][cc]);
        assign partial_sum[cc] = s0 + s1;

        assign acc_out[(cc+1)*ACCUM_W-1 : cc*ACCUM_W] = partial_sum[cc];

        // valid_out for column cc: all rows in that column are valid
        assign valid_out[cc] = pe_valid[0][cc] & pe_valid[1][cc] &
                               pe_valid[2][cc] & pe_valid[3][cc];
    end
endgenerate

// ---------------------------------------------------------------------------
// All PEs ready
// ---------------------------------------------------------------------------
wire [NUM_ROWS*NUM_COLS-1:0] ready_flat;
genvar rr, rc;
generate
    for (rr = 0; rr < NUM_ROWS; rr = rr + 1) begin : gen_rr
        for (rc = 0; rc < NUM_COLS; rc = rc + 1) begin : gen_rc
            assign ready_flat[rr*NUM_COLS+rc] = pe_ready[rr][rc];
        end
    end
endgenerate
assign all_ready = &ready_flat;

endmodule
