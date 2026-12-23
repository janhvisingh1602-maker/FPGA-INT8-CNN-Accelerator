`timescale 1ns/1ps
// =============================================================================
// Module  : ping_pong_ctrl
// Project : Energy-Efficient FPGA CNN Accelerator
// Fixed   : BRAM banks use synchronous reset (Vivado BRAM synthesis requirement)
//           Async reset only used for control registers
// =============================================================================

module ping_pong_ctrl #(
    parameter DATA_W    = 8,
    parameter ADDR_W    = 10,
    parameter DEPTH     = 784
)(
    input  wire                  clk,
    input  wire                  rst_n,

    input  wire [DATA_W-1:0]     wr_data,
    input  wire                  wr_valid,
    output wire                  wr_ready,

    output wire [DATA_W-1:0]     rd_data,
    input  wire                  rd_en,
    output wire                  rd_valid,
    output wire                  rd_empty,

    input  wire                  swap_req,
    output wire                  swap_ack,
    output wire                  active_bank
);

// ---------------------------------------------------------------------------
// State encoding
// ---------------------------------------------------------------------------
localparam ST_A_LOAD_B_COMPUTE = 2'b00;
localparam ST_B_LOAD_A_COMPUTE = 2'b01;
localparam ST_SWAP             = 2'b10;

reg [1:0] state, next_state;

// ---------------------------------------------------------------------------
// BRAM bank A and B
// Simple dual-port: one write port, one read port
// NO async reset on memory arrays (Vivado BRAM requirement)
// ---------------------------------------------------------------------------
reg [DATA_W-1:0] bank_a [0:DEPTH-1];
reg [DATA_W-1:0] bank_b [0:DEPTH-1];

// Control registers use async reset (small, not BRAM)
reg [ADDR_W-1:0] wr_ptr_a, wr_ptr_b;
reg [ADDR_W-1:0] rd_ptr_a, rd_ptr_b;
reg              a_full, b_full;
reg              a_empty_flag, b_empty_flag;

// ---------------------------------------------------------------------------
// Bank select
// ---------------------------------------------------------------------------
wire bank_a_loading   = (state == ST_B_LOAD_A_COMPUTE);
wire bank_b_loading   = (state == ST_A_LOAD_B_COMPUTE);
wire bank_a_computing = (state == ST_A_LOAD_B_COMPUTE) ||
                        (state == ST_SWAP && next_state == ST_B_LOAD_A_COMPUTE);
wire bank_b_computing = (state == ST_B_LOAD_A_COMPUTE);

assign active_bank = (state == ST_B_LOAD_A_COMPUTE) ? 1'b0 : 1'b1;
assign wr_ready    = (bank_a_loading && !a_full) ||
                     (bank_b_loading && !b_full);

// ---------------------------------------------------------------------------
// Write logic — BRAM write (no reset on memory content)
// ---------------------------------------------------------------------------
always @(posedge clk) begin
    if (wr_valid && wr_ready) begin
        if (bank_a_loading)
            bank_a[wr_ptr_a] <= wr_data;
        else if (bank_b_loading)
            bank_b[wr_ptr_b] <= wr_data;
    end
end

// Control registers (async reset OK — small registers not BRAM)
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        wr_ptr_a <= {ADDR_W{1'b0}};
        wr_ptr_b <= {ADDR_W{1'b0}};
        a_full   <= 1'b0;
        b_full   <= 1'b0;
    end else begin
        if (wr_valid && wr_ready) begin
            if (bank_a_loading) begin
                wr_ptr_a <= wr_ptr_a + 1'b1;
                if (wr_ptr_a == DEPTH - 1)
                    a_full <= 1'b1;
            end else if (bank_b_loading) begin
                wr_ptr_b <= wr_ptr_b + 1'b1;
                if (wr_ptr_b == DEPTH - 1)
                    b_full <= 1'b1;
            end
        end
        if (state == ST_SWAP) begin
            if (next_state == ST_A_LOAD_B_COMPUTE) begin
                wr_ptr_a <= {ADDR_W{1'b0}};
                a_full   <= 1'b0;
            end else begin
                wr_ptr_b <= {ADDR_W{1'b0}};
                b_full   <= 1'b0;
            end
        end
    end
end

// ---------------------------------------------------------------------------
// Read logic — BRAM read (no reset on memory content)
// ---------------------------------------------------------------------------
reg [DATA_W-1:0] rd_data_reg;
reg              rd_valid_reg;

always @(posedge clk) begin
    rd_valid_reg <= 1'b0;
    if (rd_en) begin
        if (bank_a_computing && !a_empty_flag) begin
            rd_data_reg  <= bank_a[rd_ptr_a];
            rd_valid_reg <= 1'b1;
        end else if (bank_b_computing && !b_empty_flag) begin
            rd_data_reg  <= bank_b[rd_ptr_b];
            rd_valid_reg <= 1'b1;
        end
    end
end

// Read pointer control (async reset OK)
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        rd_ptr_a     <= {ADDR_W{1'b0}};
        rd_ptr_b     <= {ADDR_W{1'b0}};
        a_empty_flag <= 1'b1;
        b_empty_flag <= 1'b1;
    end else begin
        if (rd_en) begin
            if (bank_a_computing && !a_empty_flag) begin
                rd_ptr_a <= rd_ptr_a + 1'b1;
                if (rd_ptr_a == DEPTH - 1)
                    a_empty_flag <= 1'b1;
            end else if (bank_b_computing && !b_empty_flag) begin
                rd_ptr_b <= rd_ptr_b + 1'b1;
                if (rd_ptr_b == DEPTH - 1)
                    b_empty_flag <= 1'b1;
            end
        end
        if (a_full && !bank_a_loading) a_empty_flag <= 1'b0;
        if (b_full && !bank_b_loading) b_empty_flag <= 1'b0;
        if (state == ST_SWAP) begin
            if (next_state == ST_A_LOAD_B_COMPUTE) begin
                rd_ptr_b     <= {ADDR_W{1'b0}};
                b_empty_flag <= 1'b1;
            end else begin
                rd_ptr_a     <= {ADDR_W{1'b0}};
                a_empty_flag <= 1'b1;
            end
        end
    end
end

assign rd_data  = rd_data_reg;
assign rd_valid = rd_valid_reg;
assign rd_empty = bank_a_computing ? a_empty_flag : b_empty_flag;

// ---------------------------------------------------------------------------
// State machine (async reset OK — small register)
// ---------------------------------------------------------------------------
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        state <= ST_A_LOAD_B_COMPUTE;
    else
        state <= next_state;
end

reg swap_ack_reg;
always @(*) begin
    next_state   = state;
    swap_ack_reg = 1'b0;
    case (state)
        ST_A_LOAD_B_COMPUTE: begin
            if (swap_req && a_full && b_empty_flag)
                next_state = ST_SWAP;
        end
        ST_B_LOAD_A_COMPUTE: begin
            if (swap_req && b_full && a_empty_flag)
                next_state = ST_SWAP;
        end
        ST_SWAP: begin
            if (state == ST_A_LOAD_B_COMPUTE)
                next_state = ST_B_LOAD_A_COMPUTE;
            else
                next_state = ST_A_LOAD_B_COMPUTE;
            swap_ack_reg = 1'b1;
        end
        default: next_state = ST_A_LOAD_B_COMPUTE;
    endcase
end

assign swap_ack = swap_ack_reg;

endmodule
