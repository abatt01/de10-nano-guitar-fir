# Live guitar on HDMI

The DE10-Nano plots the latest 40 ms of the guitar signal on HDMI and plays
the same 48 kHz PCM through the PCM5102A. The waveform is driven by the
guitar on Arduino A0. SW0 enables the speaker output and SW2 adds gain.
The viewer continues showing the input with the speaker muted.

## Build and run

1. Run `./fir128/live/build.sh` from the workspace. It uses the Revision E
   System CD files, Quartus 22.1, and `dtc`. Extract the System CD into `cd/`
   or set `DE10_SYSTEM_CD` to its extracted directory.
2. Copy `live_guitar_clock.rbf`, `live_guitar_clock.dtbo`, and `firmware.sha256` from
   `fir128/build/live-hdmi/` to a working directory on the board. Copy
   `activate-on-board.sh` and `viewer.c` from this directory to the same
   board directory.
3. With the verified `guitar_shared_i2s` image running and the speaker volume
   low, run these commands as root in that board directory.

   ```sh
   gcc -O2 -Wall -Wextra -Werror -std=c11 viewer.c -o viewer
   sh activate-on-board.sh
   ./viewer
   ```

To save the next two live frames that contain a strong signal, start the
viewer with `./viewer first-live.ppm second-live.ppm` and play several notes
at least half a second apart. Each saved frame was acknowledged by the FPGA
scanout. Use one viewer process at a time.

To restore the speaker-only image, stop the viewer first and run the following
as root while the `live_guitar_clock` overlay is active.

```sh
cd /sys/kernel/config/device-tree/overlays
rmdir live_guitar_clock
mkdir guitar_shared_i2s
printf '%s\n' guitar_shared_i2s.dtbo > guitar_shared_i2s/path
cat guitar_shared_i2s/status
```
