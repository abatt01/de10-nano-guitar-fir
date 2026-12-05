# HDMI waveform and delay demo

The viewer runs on the stock DE10-Nano X11 desktop. It uses the same ARM Q15
FIR reference as the benchmark and plots original and filtered samples on
shared amplitude and time scales. The 16-second input is a generated guitar-like
progression. Playback here advances the visual cursor through the clip.

Generate the clip on a Python 3 host.

```sh
python3 fir128/waveform/demo.py fir128/build/waveform
```

Build on a Linux system with X11 development headers. For the board, compile
natively and keep `viewer.c` one directory below `reference.h` and `coeff.inc`.
On the stock board with headers staged separately, add `-Iinclude` and use
`-l:libX11.so.6` to link the installed X11 runtime library.

```sh
gcc -O2 -Wall -Wextra -Werror -std=c11 fir128/waveform/viewer.c -lX11 -o viewer
DISPLAY=:0 ./viewer waveform-demo.s16le
DISPLAY=:0 ./viewer waveform-demo.s16le snapshot.ppm 4.006
```

To display samples saved from the FPGA comparison run, pass the matching
input and FPGA output files. The viewer checks the FPGA output against the
ARM FIR reference before displaying it.

```sh
DISPLAY=:0 ./viewer --fpga-output fpga-live.s16le input.s16le
DISPLAY=:0 ./viewer --fpga-output fpga-live.s16le input.s16le snapshot.ppm 0.005333
```

The stock board controls use the Linux input device for the HPS user
button and the separate device for the FPGA slide switches.

| Control | Action |
| --- | --- |
| SW0 | Move it either direction to pause or resume. |
| SW1 | Switch between FIR and bypass. In bypass both traces are the original. |
| HPS KEY0 or SW2 | Press the HPS user button or move SW2 to restart the clip. |
| SW3 | Move it either direction to exit back to the desktop. Its startup position is ignored. |

With a keyboard, Space pauses or resumes, R restarts, and Q or Escape exits.
Capture mode draws
one full-screen frame on the X11 desktop, reads back the screen, saves it as
PPM, and exits. PNG versions in the report come from those board captures.

Both traces show the same 40 ms window with no alignment shift. Dashed guides
mark times separated by the FIR group delay, 63.5 samples or 1.323 ms at 48 kHz.
This delay comes from the symmetric 128-tap FIR. The ARM timing
is the measured mean time to filter a 256-sample block during clip preparation,
including re-seeding the filter history at each block boundary. The viewer
does not program the audio FPGA or play through a codec.
