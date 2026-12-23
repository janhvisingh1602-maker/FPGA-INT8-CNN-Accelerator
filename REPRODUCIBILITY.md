# Reproducibility and limitations

## What is included

- Original six Verilog RTL files, three self-checking Verilog testbenches, all original memory files and golden JSON; content preserved.
- Portable Vivado project-creation Tcl script replacing the original machine-specific absolute paths.
- 100 MHz standalone timing model, original screenshot evidence, redacted academic report, and optional local test runner.

No Vivado or Icarus executable was available in the packaging environment. This repository was checked for archive integrity, source inventory, source preservation, memory-data shape, and relative references; synthesis and simulation must be run locally.

## Test scope

The original report gives 7 + 8 + 10 passing checks. The supplied `tb_cnn_top` directly instantiates the MAC and activation units for numerical checks and the standalone top for reset/control status checks. It does not provide bit-exact testing of complete MNIST inference. The RTL itself implements a partial single-convolution data path, with only channel 0 exposed after activation.

## Data supplied

| File | Entries |
|---|---:|
| conv1_weight.mem / conv1_bias.mem | 36 / 4 |
| conv2_weight.mem / conv2_bias.mem | 288 / 8 |
| fc1_weight.mem / fc1_bias.mem | 12,544 / 32 |
| fc2_weight.mem / fc2_bias.mem | 320 / 10 |
| sample_test_images.mem | 7,840 (10 × 784 pixels) |
| golden_outputs.json | 100 records |

The JSON entries reference individual test_image_*.txt files that were not supplied. Comparing the JSON's `true_label` and `golden_predicted_label` fields yields 6 matches in 100 records. This is a data consistency observation, not an independently measured hardware or model accuracy; it does not substantiate the higher classification accuracy quoted in the report. Re-export and validate the model weights, scale values, test vectors and golden references before relying on classification benchmarks.

## Needed to reproduce the complete AXI system

- AXI wrapper/IP source (e.g. `cnn_axi_top_v1_0`) and complete block-design Tcl or .bd
- Exact board constraints, PS7 configuration and address map
- Full convolution/inference testbench (`tb_full_conv`) with matched vectors
- Python training and quantization source, dataset instructions and host driver
- Generated bitstream and matching HWH/XSA for deployment
- Raw Vivado timing, utilization and power reports from a current run, plus benchmark logs

These artifacts are mentioned or depicted in the original report/screenshots but were not present in the supplied archive. They have not been fabricated.

## Publication

The original academic report includes author and advisor names. Student registration numbers have been redacted from the public copy. Obtain permission from the contributors and review the academic report before making the repository public. No open-source license was assigned because none was supplied.
