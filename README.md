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
[Build and run the clean HDMI viewer](https://github.com/abatt01/de10-nano-guitar-fir/tree/42f7d1016985bb2534ac0f8c9c1307d5c51bc5b4/fir128/live).

## Live FIR and delay on HDMI

The live FIR build plots the guitar input and the FPGA’s 6 kHz low-pass output
on the same 40 ms timeline. SW1 switches the speaker between clean and filtered
playback. The display reports **1.344 ms** of relative FIR-path delay. That
includes 63.5 samples of filter group delay and one sample for playback.

Both speaker modes were checked on the board with HDMI active. In the same
build, 1,792 consecutive FIR output samples matched the software reference
exactly.

[Live FIR capture 1](docs/hdmi-live-fir-1.png) ·
[Live FIR capture 2](docs/hdmi-live-fir-2.png) ·
[Build and run the live FIR viewer](https://github.com/abatt01/de10-nano-guitar-fir/tree/5ea163d573c89e8c507d8b55f6e12d73fc4f2710/fir128/live).

## Live guitar effects on HDMI

Four switches enable the FIR low-pass, distortion, room reverb, and a
170.7 ms echo. Effects can be stacked. The screen shows the live input and
speaker output on the same time axis, with the active effects marked above.

All four switches and both live traces were checked on the board. The
distortion, reverb, and echo logic also matched 40,000 reference samples
across all eight switch combinations in simulation.

[Live effects capture 1](docs/hdmi-live-effects-1.png) ·
[Live effects capture 2](docs/hdmi-live-effects-2.png) ·
[Build and run the guitar effects demo](fir128/live/README.md).

## HDMI FIR replay

The DE10-Nano replays the original guitar-style test clip alongside the saved
FPGA output, which the viewer verifies against the ARM reference. The dashed
guides are **1.323 ms (63.5 samples at 48 kHz)** apart, the calculated group
delay of the 128-tap FIR.

[Pick attack](docs/hdmi-fir-pick-attack.png) ·
[Note decay](docs/hdmi-fir-decay.png) ·
[Run the HDMI viewer](fir128/waveform/README.md)

![DE10-Nano HDMI screenshot with original and FPGA-filtered guitar waveforms](docs/hdmi-fir-pick-attack.png)
