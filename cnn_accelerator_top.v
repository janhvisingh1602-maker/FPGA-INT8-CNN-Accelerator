`timescale 1ns/1ps
// =============================================================================
// Module  : cnn_accelerator_top
// Project : Energy-Efficient FPGA CNN Accelerator
// Target  : Xilinx ZedBoard (Zynq-7000 XC7Z020)
// Description:
//   Top-level integration connecting:
//     1. Ping-Pong Memory Controller (ifmap double buffer)
//     2. Line Buffer / Matrix Generation Unit (3x3 window extraction)
//     3. 4x4 PE Array (16 MACs in parallel, zero-skipping)
//     4. Pipelined Activation Unit (ReLU + INT32->INT8 requantization)
//   Implements a single convolutional layer accelerator.
//   AXI4-Lite slave interface for PS↔PL register access (ZedBoard).
// =============================================================================

module cnn_accelerator_top #(
    parameter DATA_W    = 8,
    parameter WEIGHT_W  = 8,
    parameter ACCUM_W   = 32,
    parameter IMG_W     = 28,    // MNIST 28x28
    parameter IMG_H     = 28,
    parameter IN_CH     = 1,     // input channels
    parameter OUT_CH    = 4,     // output channels (PE array outputs 4 at once)
    parameter KSIZE     = 3,
    parameter PAD       = 1
)(
    input  wire         clk,
    input  wire         rst_n,

    // ---- AXI4-Lite slave (simplified: direct register interface) ----
    // In real ZedBoard flow, wrap with AXI4-Lite IP
    input  wire [31:0]  ctrl_reg,      // [0]=start, [1]=mode, [4:2]=shift_scale[2:0]
    output wire [31:0]  status_reg,    // [0]=done, [1]=busy

    // ---- Pixel input stream (from PS DRAM via DMA) ----
    input  wire [DATA_W-1:0]  pix_in,
    input  wire               pix_valid,
    output wire               pix_ready,

    // ---- Weight input (loaded before inference) ----
    input  wire [DATA_W-1:0]  wt_in,
    input  wire               wt_valid,
    input  wire [9:0]         wt_addr,   // address into weight ROM

    // ---- Bias input ----
    input  wire [ACCUM_W-1:0] bias_in,
    input  wire               bias_valid,
    input  wire [3:0]         bias_addr,

    // ---- Output feature map stream ----
    output wire [DATA_W-1:0]  ofmap_out,
    output wire               ofmap_valid
);

// ---------------------------------------------------------------------------
// Control decode
// ---------------------------------------------------------------------------
wire start       = ctrl_reg[0];
wire [1:0] mode  = ctrl_reg[2:1];     // activation mode
wire [4:0] shift = ctrl_reg[7:3];     // requantization shift

// ---------------------------------------------------------------------------
// Weight ROM (loaded from PS before inference)
// 4x4 PEs x 9 weights (3x3 kernel) per PE = 144 entries per output channel
// For 4 output channels: 576 total weight entries
// ---------------------------------------------------------------------------
localparam WEIGHT_ROM_DEPTH = OUT_CH * KSIZE * KSIZE * (DATA_W/DATA_W);
reg [WEIGHT_W-1:0] weight_rom [0:1023];

always @(posedge clk) begin
    if (wt_valid)
        weight_rom[wt_addr] <= wt_in;
end

// Bias registers (one per output channel)
reg signed [ACCUM_W-1:0] bias_regs [0:OUT_CH-1];
integer bi;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        for (bi = 0; bi < OUT_CH; bi = bi + 1)
            bias_regs[bi] <= {ACCUM_W{1'b0}};
    else if (bias_valid)
        bias_regs[bias_addr] <= bias_in;
end

// ---------------------------------------------------------------------------
// Ping-Pong memory (double buffer for ifmap)
// ---------------------------------------------------------------------------
wire [DATA_W-1:0] pp_rd_data;
wire              pp_rd_valid;
wire              pp_rd_empty;
wire              pp_wr_ready;
wire              pp_swap_ack;
reg               pp_swap_req;

ping_pong_ctrl #(
    .DATA_W (DATA_W),
    .ADDR_W (10),
    .DEPTH  (IMG_W * IMG_H)
) u_pingpong (
    .clk        (clk),
    .rst_n      (rst_n),
    .wr_data    (pix_in),
    .wr_valid   (pix_valid),
    .wr_ready   (pp_wr_ready),
    .rd_data    (pp_rd_data),
    .rd_en      (1'b1),
    .rd_valid   (pp_rd_valid),
    .rd_empty   (pp_rd_empty),
    .swap_req   (pp_swap_req),
    .swap_ack   (pp_swap_ack),
    .active_bank()
);
// pix_ready now registered in output stage (see bottom of file)

// ---------------------------------------------------------------------------
// Line Buffer (3x3 sliding window)
// ---------------------------------------------------------------------------
wire [KSIZE*KSIZE*DATA_W-1:0] window_data;
wire                           window_valid;
wire                           buf_full;

line_buffer #(
    .DATA_W   (DATA_W),
    .IMG_W    (IMG_W),
    .IMG_H    (IMG_H),
    .CHANNELS (IN_CH),
    .KSIZE    (KSIZE),
    .PAD      (PAD)
) u_linebuf (
    .clk          (clk),
    .rst_n        (rst_n),
    .pix_in       (pp_rd_data),
    .pix_valid    (pp_rd_valid),
    .window_out   (window_data),
    .window_valid (window_valid),
    .buf_full     (buf_full)
);

// ---------------------------------------------------------------------------
// Weight mux: select 4x4 PE weights from ROM based on current kernel position
// For simplicity: broadcast same 9-weight row to all 4 input rows of PE array
// In full design: each PE row gets different input channel weights
// ---------------------------------------------------------------------------
wire [DATA_W*16*WEIGHT_W-1:0] pe_weights;

// Pack weight ROM slice for PE array
// weight_rom[0..8]   = output ch 0 weights (3x3)
// weight_rom[9..17]  = output ch 1 weights
// weight_rom[18..26] = output ch 2 weights
// weight_rom[27..35] = output ch 3 weights
genvar pw;
generate
    for (pw = 0; pw < 4*4; pw = pw + 1) begin : gen_wt_pack
        // Map PE [row][col] to weight_rom
        // col = output channel index, row = kernel position group
        assign pe_weights[(pw+1)*WEIGHT_W-1 -: WEIGHT_W] =
               weight_rom[(pw % 4)*9 + (pw / 4)];
    end
endgenerate

// Bias pack for PE array
wire [OUT_CH*ACCUM_W-1:0] pe_bias;
genvar pb;
generate
    for (pb = 0; pb < OUT_CH; pb = pb + 1) begin : gen_bias_pack
        assign pe_bias[(pb+1)*ACCUM_W-1 -: ACCUM_W] = bias_regs[pb];
    end
endgenerate

// ---------------------------------------------------------------------------
// 4x4 PE Array
// ---------------------------------------------------------------------------
wire [OUT_CH*ACCUM_W-1:0] pe_acc_out;
wire [OUT_CH-1:0]          pe_valid_out;
wire                        pe_all_ready;

// Activation input: broadcast first 4 pixels of window to 4 PE rows
wire [4*DATA_W-1:0] pe_act_in;
assign pe_act_in = window_data[4*DATA_W-1:0];

// Load bias at start of each output pixel computation
reg load_bias_r, acc_clear_r;

pe_array_4x4 #(
    .DATA_W      (DATA_W),
    .WEIGHT_W    (WEIGHT_W),
    .ACCUM_W     (ACCUM_W),
    .ACCUM_DEPTH (KSIZE*KSIZE),
    .NUM_ROWS    (4),
    .NUM_COLS    (OUT_CH)
) u_pe_array (
    .clk        (clk),
    .rst_n      (rst_n),
    .act_in     (pe_act_in),
    .wt_in      (pe_weights),
    .bias_in    (pe_bias),
    .valid_in   (window_valid),
    .load_bias  (load_bias_r),
    .acc_clear  (acc_clear_r),
    .acc_out    (pe_acc_out),
    .valid_out  (pe_valid_out),
    .all_ready  (pe_all_ready)
);

// ---------------------------------------------------------------------------
// Activation Unit: process first output channel (ch0) output
// Extend to all 4 channels in full design
// ---------------------------------------------------------------------------
wire [DATA_W-1:0] act_out_ch0;
wire              act_valid_ch0;

activation_unit #(
    .IN_W   (ACCUM_W),
    .OUT_W  (DATA_W),
    .FRAC_W (DATA_W)
) u_act (
    .clk         (clk),
    .rst_n       (rst_n),
    .data_in     (pe_acc_out[ACCUM_W-1:0]),
    .valid_in    (pe_valid_out[0]),
    .act_mode    (mode),
    .shift_scale (shift),
    .data_out    (act_out_ch0),
    .valid_out   (act_valid_ch0)
);

assign ofmap_out   = act_out_ch0;
assign ofmap_valid = act_valid_ch0;

// ---------------------------------------------------------------------------
// Control FSM
// Fixed: Added FSM_SWAP state and pixel_loaded flag to prevent
//        immediate DONE on first run (bank A empty at reset)
// ---------------------------------------------------------------------------
localparam FSM_IDLE    = 3'd0;
localparam FSM_LOAD    = 3'd1;
localparam FSM_SWAP    = 3'd4;  // wait for ping-pong swap to complete
localparam FSM_COMPUTE = 3'd2;
localparam FSM_DONE    = 3'd3;

reg [2:0] fsm_state;
reg       done_flag;
reg       pixel_loaded;   // goes 1 once pixels have been written to buffer

// Track that at least 1 pixel was written
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        pixel_loaded <= 1'b0;
    else if (pix_valid && pp_wr_ready)
        pixel_loaded <= 1'b1;
    else if (fsm_state == FSM_IDLE)
        pixel_loaded <= 1'b0;
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        fsm_state   <= FSM_IDLE;
        done_flag   <= 1'b0;
        load_bias_r <= 1'b0;
        acc_clear_r <= 1'b0;
        pp_swap_req <= 1'b0;
    end else begin
        load_bias_r <= 1'b0;
        acc_clear_r <= 1'b0;
        pp_swap_req <= 1'b0;

        case (fsm_state)
            FSM_IDLE: begin
                done_flag <= 1'b0;
                if (start) begin
                    acc_clear_r <= 1'b1;
                    fsm_state   <= FSM_LOAD;
                end
            end

            FSM_LOAD: begin
                // Wait until buffer is full (wr_ready goes low)
                // AND pixels have actually been written
                if (!pp_wr_ready && pixel_loaded) begin
                    // Buffer full - request swap so loaded bank becomes compute bank
                    pp_swap_req <= 1'b1;
                    fsm_state   <= FSM_SWAP;
                end
            end

            FSM_SWAP: begin
                // Wait one cycle for swap to register, then start compute
                load_bias_r <= 1'b1;
                fsm_state   <= FSM_COMPUTE;
            end

            FSM_COMPUTE: begin
                // Run until read buffer is empty (all pixels consumed)
                if (pp_rd_empty && pixel_loaded) begin
                    pp_swap_req <= 1'b1;
                    fsm_state   <= FSM_DONE;
                end
            end

            FSM_DONE: begin
                done_flag <= 1'b1;
                if (!start)
                    fsm_state <= FSM_IDLE;
            end

            default: fsm_state <= FSM_IDLE;
        endcase
    end
end

// ---------------------------------------------------------------------------
// Registered outputs (breaks long path to output pins - timing fix)
// status_reg and pix_ready are registered one cycle before leaving the chip
// ---------------------------------------------------------------------------
reg [31:0] status_reg_ff;
reg        pix_ready_ff;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        status_reg_ff <= 32'h0;
        pix_ready_ff <= 1'b1;   // ready after reset
    end else begin
        status_reg_ff <= {{30{1'b0}},
                           (fsm_state != FSM_IDLE && fsm_state != FSM_DONE),
                           done_flag};
        pix_ready_ff  <= pp_wr_ready;
    end
end

assign status_reg = status_reg_ff;
assign pix_ready  = pix_ready_ff;

endmodule
