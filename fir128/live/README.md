# Live guitar effects on HDMI

The DE10-Nano plots the guitar input and the exact samples sent to the DAC on
a shared 40 ms timeline. The FPGA processes and plays audio at 48 kHz.
The display shows which switches are on.

| Switch | Up |
| --- | --- |
| SW0 | 128-tap, 6 kHz FIR low-pass |
| SW1 | Distortion with a driven, symmetric clipper |
| SW2 | Short room reverb with a repeating decay |
| SW3 | Single echo repeat after 170.7 ms |

Each switch enables its effect independently. All switches down gives clean
passthrough. Any switches can be on together. The order is FIR, distortion,
reverb, then echo. Use the speaker's volume control. The FPGA keeps the gain
used by the previous build with boost enabled.

The display shows **1.344 ms** of relative FIR-path delay when SW0 is up. That
includes 63.5 samples of group delay and one sample for playback. The reverb
mixes in decaying reflections about 17, 30, and 44 ms after the direct sound.
The echo adds a quieter copy while keeping the direct sound.

## Build and run

1. Run `./fir128/live/build.sh` from the workspace. It uses Quartus Prime
   Lite 22.1, `dtc`, and the Terasic Revision E System CD. Extract the CD
   into `cd/` or set `DE10_SYSTEM_CD` to its extracted directory.
2. Copy `live_guitar_effects.rbf`, `live_guitar_effects.dtbo`, and
   `firmware.sha256` from `fir128/build/live-hdmi-effects/` to a working
   directory on the board. Copy `activate-on-board.sh` and `viewer.c` there
   as well.
3. With the [verified live FIR image][fir] applied, stop its older viewer.
   Set the speaker volume low and start with all four switches down. Run
   these commands as root from the working directory.

   ```sh
   gcc -O2 -Wall -Wextra -Werror -std=c11 viewer.c -o viewer
   sh activate-on-board.sh
   ./viewer
   ```

To save two live frames, start the viewer with
`./viewer first-live.ppm second-live.ppm` and play several notes at least
half a second apart. Each saved frame has been acknowledged by the FPGA
scanout. Use one viewer process at a time.

To restore the verified FIR build, stop the effects viewer and run the
following as root while the effects overlay is active. Restart the viewer
from the previous build afterward.

```sh
cd /sys/kernel/config/device-tree/overlays
rmdir live_guitar_effects
mkdir live_guitar_fir_io
printf '%s\n' live_guitar_fir_io.dtbo > live_guitar_fir_io/path
cat live_guitar_fir_io/status
```

[fir]: https://github.com/abatt01/de10-nano-guitar-fir/tree/5ea163d573c89e8c507d8b55f6e12d73fc4f2710/fir128/live
