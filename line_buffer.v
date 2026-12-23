`timescale 1ns/1ps
// =============================================================================
// Module  : line_buffer
// Project : Energy-Efficient FPGA CNN Accelerator
// Description:
//   Sliding-window line buffer for 3x3 convolution kernel extraction.
//   - Stores 3 lines of the input feature map in on-chip BRAMs
//   - Outputs a full 3x3 pixel window every clock cycle (after fill)
//   - Implements ping-pong between 3 line memories using circular indexing
//   - Based on the Matrix Generation (MG) unit concept from Kim et al., 2023
//   - Parameters: feature map width, data width, number of channels
// =============================================================================

module line_buffer #(
    parameter DATA_W    = 8,          // pixel data width
    parameter IMG_W     = 28,         // feature map width  (MNIST = 28)
    parameter IMG_H     = 28,         // feature map height
    parameter CHANNELS  = 1,          // input channels
    parameter KSIZE     = 3,          // kernel size (3x3)
    parameter PAD       = 1           // zero-padding (1 for same padding)
)(
    input  wire                        clk,
    input  wire                        rst_n,

    // Input stream: one pixel per clock
    input  wire [DATA_W-1:0]           pix_in,
    input  wire                        pix_valid,

    // Output: 3x3 window = KSIZE*KSIZE pixels
    output reg  [KSIZE*KSIZE*DATA_W-1:0] window_out,
    output reg                           window_valid,

    // Status
    output wire                          buf_full    // buffer has enough lines
);

// ---------------------------------------------------------------------------
// Localparams
// ---------------------------------------------------------------------------
localparam LINE_DEPTH = IMG_W + 2*PAD;  // padded line width
localparam NUM_LINES  = KSIZE;          // need 3 line buffers for 3x3

// ---------------------------------------------------------------------------
// 3 Line memories (circular, implemented as shift registers on FPGA BRAM)
// line_mem[buf_idx][pixel_col] = DATA_W bits
// ---------------------------------------------------------------------------
reg [DATA_W-1:0] line_mem [0:NUM_LINES-1][0:LINE_DEPTH-1];

// Write pointers / counters
reg [$clog2(LINE_DEPTH)-1:0]   col_cnt;      // current column position
reg [$clog2(IMG_H+1)-1:0]      row_cnt;      // current row being written
reg [1:0]                       wr_buf;       // which line buffer to write to (0,1,2)
reg [$clog2(IMG_H+1)-1:0]      lines_filled; // how many lines have been filled

// Read pointer (sliding window reads 3 consecutive lines)
reg [$clog2(LINE_DEPTH)-1:0]   rd_col;       // reading column position
reg                             reading;

// ---------------------------------------------------------------------------
// Write logic: fill line buffers with incoming pixels
// ---------------------------------------------------------------------------
integer i, j;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        col_cnt      <= {($clog2(LINE_DEPTH)){1'b0}};
        row_cnt      <= {($clog2(IMG_H+1)){1'b0}};
        wr_buf       <= 2'd0;
        lines_filled <= {($clog2(IMG_H+1)){1'b0}};
        // Initialize memories to zero (padding)
        for (i = 0; i < NUM_LINES; i = i + 1)
            for (j = 0; j < LINE_DEPTH; j = j + 1)
                line_mem[i][j] <= {DATA_W{1'b0}};
    end else if (pix_valid) begin
        // Write pixel into current line buffer at current column (with padding offset)
        line_mem[wr_buf][col_cnt + PAD] <= pix_in;

        if (col_cnt == IMG_W - 1) begin
            // End of row: advance to next line buffer (circular)
            col_cnt      <= {($clog2(LINE_DEPTH)){1'b0}};
            row_cnt      <= row_cnt + 1'b1;
            wr_buf       <= (wr_buf == NUM_LINES-1) ? 2'd0 : wr_buf + 1'b1;
            lines_filled <= (lines_filled < NUM_LINES) ? lines_filled + 1'b1 : lines_filled;
        end else begin
            col_cnt <= col_cnt + 1'b1;
        end
    end
end

assign buf_full = (lines_filled >= NUM_LINES);

// ---------------------------------------------------------------------------
// Read logic: extract 3x3 window
// Reads 3 consecutive rows from the 3 circular line buffers
// ---------------------------------------------------------------------------
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        window_out   <= {(KSIZE*KSIZE*DATA_W){1'b0}};
        window_valid <= 1'b0;
        rd_col       <= {($clog2(LINE_DEPTH)){1'b0}};
        reading      <= 1'b0;
    end else begin
        window_valid <= 1'b0;

        if (buf_full && pix_valid) begin
            // Generate 3x3 window centered at current position
            // Row 0 (top):    line_mem[(wr_buf+0)%3][col:col+2]
            // Row 1 (middle): line_mem[(wr_buf+1)%3][col:col+2]
            // Row 2 (bottom): line_mem[(wr_buf+2)%3][col:col+2]
            // Using col_cnt-1 as center because pixel just written

            begin : window_gen
                integer row_k, col_k;
                reg [$clog2(LINE_DEPTH)-1:0] c_base;
                reg [1:0] buf_sel;
                c_base = (col_cnt == 0) ? (IMG_W - 1 + PAD - 1) : (col_cnt + PAD - 2);

                for (row_k = 0; row_k < KSIZE; row_k = row_k + 1) begin
                    buf_sel = (wr_buf + row_k) % NUM_LINES;
                    for (col_k = 0; col_k < KSIZE; col_k = col_k + 1) begin
                        window_out[(row_k*KSIZE + col_k + 1)*DATA_W - 1 -:DATA_W]
                            <= line_mem[buf_sel][c_base + col_k];
                    end
                end
            end
            window_valid <= 1'b1;
        end
    end
end

endmodule
