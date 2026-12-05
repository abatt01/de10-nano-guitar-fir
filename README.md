# DE10-Nano fixed-point FIR accelerator

A 128-tap low-pass FIR for signed 16-bit PCM. The Cyclone V FPGA reads samples from HPS DDR, filters them, writes the results back, and signals completion to Linux with an interrupt. The board runner compares the FPGA output bit-for-bit with a Cortex-A9 C implementation and reports elapsed times for both paths.

[Build, validate, run on the board, and restore the prior FPGA image](fir128/README.md).

The project includes the FIR RTL, ARM runner, deterministic audio fixture generator, integer reference, RTL testbench, and device-tree overlay. The FPGA build uses Terasic's Revision E System CD as an external dependency.

The [living project report](docs/guitar-fir-report.pdf) records the system design,
validation evidence, and hardware bring-up status.

## Live board result

The ARM and FPGA produced identical output for all 16,384 samples in one
generated guitar-style clip. The ARM took **22.968 ms** and the FPGA path took
**47.828 ms end to end**, including memory transfers and the interrupt wait.

[Terminal output](docs/guitar-fir-terminal.png) ·
[Input and filtered waveforms](docs/guitar-fir-waveform.png) ·
[Raw timing log](docs/guitar-fir-live.txt)

[FPGA profiling and four-tap results](docs/fir-profiling.md)

[Dual-core ARM and wider FPGA benchmarks](docs/fir-multicore.md)

[NEON ARM and buffered FPGA evaluation](docs/fir-buffered.md)

[Standalone FPGA I²S test tone and DAC bring-up](audio-tone/README.md).

## Live guitar on HDMI

The live HDMI build plots 40 ms of guitar input from the DE10-Nano’s ADC
while sending clean audio to the PCM5102A.

The DE10-Nano captured both frames from the live ADC while driving the HDMI
monitor and playing clean guitar through the PCM5102A during the board test.

[Pick attack](docs/hdmi-live-guitar-attack.png) ·
[Sustained note](docs/hdmi-live-guitar-note.png) ·
[Build and run the live viewer](fir128/live/README.md).

## HDMI FIR replay

The DE10-Nano replays the original guitar-style test clip alongside the saved
FPGA output, which the viewer verifies against the ARM reference. The dashed
guides are **1.323 ms (63.5 samples at 48 kHz)** apart, the calculated group
delay of the 128-tap FIR.

[Pick attack](docs/hdmi-fir-pick-attack.png) ·
[Note decay](docs/hdmi-fir-decay.png) ·
[Run the HDMI viewer](fir128/waveform/README.md)

![DE10-Nano HDMI screenshot with original and FPGA-filtered guitar waveforms](docs/hdmi-fir-pick-attack.png)
