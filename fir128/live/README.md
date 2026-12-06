# Live guitar FIR on HDMI

The DE10-Nano plots the clean input from Arduino A0 and the FPGA’s 128-tap,
6 kHz low-pass output on a shared 40 ms timeline. The PCM5102A plays either
signal at 48 kHz. The FPGA keeps calculating and plotting the FIR output
while the speaker plays the clean signal.

| Switch | Down | Up |
| --- | --- | --- |
| SW0 | Mute | Enable speaker output |
| SW1 | Clean guitar | FIR-filtered guitar |
| SW2 | Normal gain | Add 12 dB of gain |

The HDMI readout shows **1.344 ms** of relative FIR-path delay. The symmetric
FIR contributes 63.5 samples (1.323 ms) of group delay. The filtered result
plays at the next I²S frame boundary, which adds one sample (0.021 ms).
Both traces use the sample timeline at the DAC input.

## Build and run

1. Run `./fir128/live/build.sh` from the workspace. It uses Quartus Prime
   Lite 22.1, `dtc`, and the Terasic Revision E System CD. Extract the CD
   into `cd/` or set `DE10_SYSTEM_CD` to its extracted directory.
2. Copy `live_guitar_fir_io.rbf`, `live_guitar_fir_io.dtbo`, and `firmware.sha256`
   from `fir128/build/live-hdmi-fir/` to a working directory on the board.
   Copy `activate-on-board.sh` and `viewer.c` there as well.
3. With the [verified clean HDMI image][clean] applied, stop its old viewer.
   Run the following as root from the working directory, with the speaker
   volume low.

   ```sh
   gcc -O2 -Wall -Wextra -Werror -std=c11 viewer.c -o viewer
   sh activate-on-board.sh
   ./viewer
   ```

To save two live frames, start the viewer with
`./viewer first-live.ppm second-live.ppm` and play several notes at least
half a second apart. Each saved frame has been acknowledged by the FPGA
scanout. Use one viewer process at a time.

To restore clean HDMI, stop the viewer and run the following as root while
the FIR overlay is active. Restart the clean HDMI viewer afterward.

```sh
cd /sys/kernel/config/device-tree/overlays
rmdir live_guitar_fir_io
mkdir live_guitar_clock
printf '%s\n' live_guitar_clock.dtbo > live_guitar_clock/path
cat live_guitar_clock/status
```

[clean]: https://github.com/abatt01/de10-nano-guitar-fir/tree/42f7d1016985bb2534ac0f8c9c1307d5c51bc5b4/fir128/live
