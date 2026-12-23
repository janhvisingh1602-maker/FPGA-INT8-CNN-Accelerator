# Energy-Efficient INT8 CNN Accelerator on FPGA

Verilog RTL prototype of a convolutional neural network accelerator for AMD/Xilinx Zynq-7000, targeting the ZedBoard (XC7Z020-CLG484-1) at a nominal 100 MHz. The core explores fixed-point MACs, zero-operand isolation, parallel processing elements, and on-chip feature-map buffering.

> **Scope:** This repository contains the supplied standalone RTL and testbenches. The separate AXI-integrated system pictured below is documented as historical implementation evidence; its AXI wrapper, block-design source, bitstream, and host software were not supplied. The standalone top is a convolution-layer prototype, not a complete deployable MNIST classifier.

## Architecture

```mermaid
flowchart LR
    A[Pixel stream] --> B[Ping-pong memory]
    B --> C[3x3 line buffer]
    C --> D[4x4 MAC PE array]
    W[Weight and bias loading] --> D
    D --> E[Activation and requantization]
    E --> F[Feature-map output: channel 0]
    G[Control registers and FSM] -.-> B
    G -.-> D
    G -.-> E
```

- **INT8 arithmetic:** unsigned 8-bit activations and signed 8-bit weights; signed 32-bit accumulation.
- **Zero-operand skipping:** masks operands and holds the accumulator on zero-valued inputs. Slots still count toward the accumulation length; this is not variable-latency cycle skipping.
- **4 × 4 PE array:** sixteen parameterized processing elements, with column-wise reduction.
- **Ping-pong buffering:** two image banks and a sliding 3 × 3 window generator.
- **Activation:** pipelined ReLU/ReLU6/linear processing, adjustable right shift, and 8-bit saturation.
- **Control:** direct register and stream interfaces in the supplied top (not a complete AXI protocol implementation).

## Vivado implementation evidence

The original project screenshots show a separate Zynq PS + AXI DMA integration in Vivado 2025.2.

![AXI block design](docs/images/axi-block-design.webp)

| Screenshot metric | Value |
|---|---:|
| Target device | xc7z020clg484-1 |
| Setup WNS | +2.104 ns |
| Hold WHS | +0.024 ns |
| Setup / hold failing endpoints | 0 / 0 |
| Total estimated on-chip power | 1.683 W |
| Dynamic estimated power | 1.547 W |
| Junction temperature estimate | 44.4 °C |

[Timing summary](docs/images/implemented-timing.webp) · [Power summary](docs/images/implemented-power.webp) · [Synthesized netlist](docs/images/synthesized-netlist.webp) · [Waveform](docs/images/sim-output-valid.webp)

These are saved tool screenshots, not a new reproducible run of the packaged RTL. Some screenshots explicitly show an out-of-date implementation warning. Power is a Vivado estimate, not board-measured power.

## Repository structure

```text
.
├── rtl/                  # Six supplied Verilog design modules and memory files
│   ├── activation/
│   ├── memory/
│   ├── pe/
│   └── top/
├── tb/                   # Three original testbenches and memory files
├── weights/              # Original quantized weights, biases and reference JSON
├── constraints/          # Standalone timing constraints
├── scripts/              # Optional Icarus test runner
├── docs/
│   ├── images/           # Eight original Vivado screenshots
│   ├── reports/          # Supplied academic report (student IDs redacted)
│   ├── ARCHITECTURE.md
│   ├── RESULTS.md
│   └── REPRODUCIBILITY.md
├── create_project.tcl     # Portable Vivado project creation
└── README.md
```

## Getting started

### Vivado (recommended)

1. Install Vivado with Zynq-7000 device support; the screenshots use version 2025.2.
2. Extract the repository to a local folder.
3. Open Vivado, and in its Tcl Console run (replace the path):

   ```tcl
   source {C:/path/to/repository/create_project.tcl}
   ```

   Alternatively, from the repository directory with Vivado on PATH:

   ```bash
   vivado -mode batch -source create_project.tcl
   ```

4. Open the generated `build/vivado/cnn_accelerator.xpr` if necessary.
5. Under Simulation Sources, right-click the desired testbench and select **Set as Top**.
6. Run Behavioral Simulation, then run all. Review the Tcl console for the pass/fail summary.

| Testbench | Intended checks | Expected pass count from original report |
|---|---|---:|
| `tb_mac_pe` | MAC accumulation and zero operands | 7 |
| `tb_activation_unit` | ReLU, linear, shifts, saturation | 8 |
| `tb_cnn_top` | Direct MAC/activation checks and top reset/control | 10 |

For standalone synthesis, select `cnn_accelerator_top` as synthesis top and run Synthesis. Inspect utilization and timing. The included XDC models a 100 MHz core clock and example external delays; it is not a board pinout. Do not generate/program a ZedBoard bitstream from this standalone project without completing board-level integration and constraints.

### Optional Icarus Verilog

With Python 3, `iverilog`, and `vvp` installed:

```bash
python scripts/run_tests.py
```

This runner checks the supplied testbench pass/fail summaries and returns a nonzero exit status on failures. The original benches target XSim; Icarus compatibility has not been verified in this packaging environment.

## Documentation

- [RTL architecture and interfaces](docs/ARCHITECTURE.md)
- [Implementation results and screenshot gallery](docs/RESULTS.md)
- [Reproducibility, missing artifacts and data notes](docs/REPRODUCIBILITY.md)
- [Original academic report (public copy)](docs/reports/FPGA_CNN_Project_Report.pdf)
- [Credits and publication rights](CREDITS.md)

## Attribution

The supplied academic report credits Megarunnisha and Janhvi Singh, with faculty advisor Dr. Srikant Kumar Mohanty, Amrita Vishwa Vidyapeetham. No open-source license was supplied. See [CREDITS.md](CREDITS.md) before redistributing.
