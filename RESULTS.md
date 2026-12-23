# Results and implementation evidence

## Saved Vivado screenshots

| Metric | Supplied screenshot value |
|---|---:|
| Setup WNS | +2.104 ns |
| Setup TNS | 0 ns |
| Setup failing endpoints | 0 |
| Hold WHS | +0.024 ns |
| Hold THS | 0 ns |
| Hold failing endpoints | 0 |
| Pulse-width slack | +8.750 ns |
| Pulse-width failing endpoints | 0 |
| Setup / hold endpoints | 21,477 each |
| Pulse-width endpoints | 9,870 |
| Total on-chip estimated power | 1.683 W |
| Dynamic estimated power | 1.547 W |
| PS7 dynamic estimate | 1.527 W |
| Logic dynamic estimate | 0.004 W |
| Junction temperature estimate | 44.4 °C |

The screenshots are historical outputs for the separate `cnn_axi` project. Some show “Synthesis and Implementation Out-of-date.” They do not establish fresh timing closure for this repository or board-measured power.

![Timing summary](images/implemented-timing.webp)

![Power estimate](images/implemented-power.webp)

## System integration and synthesis

![Block design](images/axi-block-design.webp)

![Synthesized wrapper](images/synthesized-wrapper.webp)

![Synthesized connectivity](images/synthesized-netlist.webp)

## Behavioral simulation

The following captures are from `tb_full_conv`, a bench not present in the supplied archive. They show the interface, internal FSM/counters and output-valid activity; they are not a complete bit-exact classification check.

![Interface waveform](images/sim-interface.webp)

![FSM waveform](images/sim-fsm.webp)

![Output-valid waveform](images/sim-output-valid.webp)

## Supplied report versus reproducible evidence

The academic report describes 25 passing unit/system checks and additional benchmark values for standalone and integrated builds. It also gives claims about latency, FPS and accuracy. The standalone RTL, three benches, supplied weights and images are available here; the exact software pipeline, AXI wrapper, block design, full-convolution bench, raw implementation reports and deployment artifacts are missing. The report is included for provenance; its broader benchmark claims have not been independently reproduced. Its timing and power values refer to other snapshots and differ from the screenshots above.

See [reproducibility notes](REPRODUCIBILITY.md).
