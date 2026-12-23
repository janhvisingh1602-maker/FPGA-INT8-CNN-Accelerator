# RTL architecture and interfaces

## Modules

| Module | Role |
|---|---|
| `rtl/pe/mac_pe.v` | Signed weight × unsigned activation MAC; zero detector and operand isolation, bias preload, accumulation counter, valid/ready. |
| `rtl/pe/pe_array_4x4.v` | Instantiates a grid of PEs, broadcasts row activations, distributes weights and combines partial sums per column. |
| `rtl/memory/ping_pong_ctrl.v` | Two memory banks, write/read pointers, ready/empty and swap control. Default depth 784 bytes per bank. |
| `rtl/memory/line_buffer.v` | Three buffered rows and padded 3×3 window generation. |
| `rtl/activation/activation_unit.v` | Pipelined activation, arithmetic right shift and unsigned output saturation. |
| `rtl/top/cnn_accelerator_top.v` | Integrates buffers, weights, bias registers, PE array, activation, and FSM. |

## Default configuration

| Parameter | Value |
|---|---:|
| Input image | 28 × 28, single channel |
| Weights | INT8 signed |
| Activation / output | 8-bit unsigned |
| Accumulator | 32-bit signed |
| Kernel / padding | 3 × 3 / 1 |
| PE grid | 4 × 4 |
| Output channel parameter | 4 |
| Exposed activation channel | Channel 0 only |
| Clock constraint | 10 ns (100 MHz) |

The weight storage in the top is a 1024-entry array, loaded through a write interface. The default data path packs selected weights and the first four pixels of the window into the PE array. The top source explicitly describes the mapping and channel-0 activation as simplified. It is not a complete multi-layer convolution scheduler.

## Top-level ports

| Signal | Direction | Width | Purpose |
|---|---|---:|---|
| clk | In | 1 | Clock |
| rst_n | In | 1 | Active-low reset |
| ctrl_reg | In | 32 | Start, activation mode, requantization shift |
| status_reg | Out | 32 | Done and busy |
| pix_in | In | 8 | Activation/pixel |
| pix_valid | In | 1 | Input valid |
| pix_ready | Out | 1 | Input ready |
| wt_in | In | 8 | Weight value |
| wt_valid | In | 1 | Weight write enable |
| wt_addr | In | 10 | Weight index |
| bias_in | In | 32 | Bias value |
| bias_valid | In | 1 | Bias write enable |
| bias_addr | In | 4 | Bias index |
| ofmap_out | Out | 8 | Output feature-map activation |
| ofmap_valid | Out | 1 | Output valid |

Control decoding from RTL: bit 0 start; bits 2:1 activation mode (00 ReLU, 01 ReLU6, 10 linear); bits 7:3 shift. Status bit 0 done, bit 1 busy. These are register signals, not AXI byte addresses.

FSM: IDLE → LOAD → SWAP → COMPUTE → DONE → IDLE after start deassertion. The RTL contains registered status and pixel-ready outputs.

## AXI system in the screenshots

The separately captured block design connects Zynq PS7, AXI interconnects, AXI DMA, accelerator IP, reset module and interrupt concatenation. The actual AXI wrapper and Vivado BD source are not included. The standalone port list above cannot substitute for an AXI-Lite/AXI-Stream protocol wrapper.
