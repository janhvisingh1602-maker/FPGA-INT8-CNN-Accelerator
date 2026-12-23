`timescale 1ns/1ps
// =============================================================================
// Module  : activation_unit
// Project : Energy-Efficient FPGA CNN Accelerator
// Description:
//   Pipelined activation unit supporting:
//     - ReLU  : max(0, x)
//     - ReLU6 : min(max(0,x), 6<<FRAC_BITS)
//     - Linear: passthrough (bypass for last layer)
//   Additionally performs:
//     - INT32 -> INT8 re-quantization via configurable right-shift
//     - Saturation/clamping to [0, 255] for unsigned INT8 output
//   Fully pipelined: 2 clock cycles latency
// =============================================================================

module activation_unit #(
    parameter IN_W    = 32,     // input accumulator width (INT32)
    parameter OUT_W   = 8,      // output quantized width  (INT8 unsigned)
    parameter FRAC_W  = 8       // fractional bits for fixed-point scaling
)(
    input  wire                  clk,
    input  wire                  rst_n,

    // Input
    input  wire [IN_W-1:0]       data_in,      // signed INT32 from accumulator
    input  wire                  valid_in,
    input  wire [1:0]            act_mode,      // 00=ReLU, 01=ReLU6, 10=Linear
    input  wire [4:0]            shift_scale,   // right-shift amount (0-31)

    // Output
    output reg  [OUT_W-1:0]      data_out,      // unsigned INT8
    output reg                   valid_out
);

// ---------------------------------------------------------------------------
// Act mode encoding
// ---------------------------------------------------------------------------
localparam MODE_RELU   = 2'b00;
localparam MODE_RELU6  = 2'b01;
localparam MODE_LINEAR = 2'b10;

// ---------------------------------------------------------------------------
// Pipeline Stage 1: Apply activation function
// ---------------------------------------------------------------------------
reg signed [IN_W-1:0]  stage1_data;
reg [1:0]              stage1_mode;
reg [4:0]              stage1_shift;
reg                    stage1_valid;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        stage1_data  <= {IN_W{1'b0}};
        stage1_mode  <= MODE_RELU;
        stage1_shift <= 5'd0;
        stage1_valid <= 1'b0;
    end else begin
        stage1_valid <= valid_in;
        stage1_mode  <= act_mode;
        stage1_shift <= shift_scale;

        case (act_mode)
            MODE_RELU: begin
                // ReLU: clamp negative to zero
                stage1_data <= ($signed(data_in) > 0) ? data_in : {IN_W{1'b0}};
            end
            MODE_RELU6: begin
                // ReLU6: clamp to [0, 6 * 2^FRAC_W]
                if ($signed(data_in) <= 0)
                    stage1_data <= {IN_W{1'b0}};
                else if ($signed(data_in) > (6 << FRAC_W))
                    stage1_data <= (6 << FRAC_W);
                else
                    stage1_data <= data_in;
            end
            MODE_LINEAR: begin
                // No clamping: pass through for linear layers
                stage1_data <= data_in;
            end
            default: stage1_data <= {IN_W{1'b0}};
        endcase
    end
end

// ---------------------------------------------------------------------------
// Pipeline Stage 2: Re-quantize INT32 -> INT8
// Right-shift by shift_scale and saturate to [0, 255]
// ---------------------------------------------------------------------------
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        data_out  <= {OUT_W{1'b0}};
        valid_out <= 1'b0;
    end else begin
        valid_out <= stage1_valid;

        if (stage1_valid) begin
            // Arithmetic right-shift (keeps sign for signed values)
            // For ReLU output, value is always >= 0 so no sign issue
            begin : requantize
                reg [IN_W-1:0] shifted;
                shifted = stage1_data >> stage1_shift;

                // Saturating clamp to [0, 2^OUT_W - 1]
                if (shifted > {{(IN_W-OUT_W){1'b0}}, {OUT_W{1'b1}}})
                    data_out <= {OUT_W{1'b1}};   // saturate to 255
                else
                    data_out <= shifted[OUT_W-1:0];
            end
        end
    end
end

endmodule
