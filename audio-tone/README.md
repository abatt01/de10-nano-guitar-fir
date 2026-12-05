# DE10-Nano Rev E guitar passthrough and audio test tone

This standalone Quartus project reads the onboard LTC2308 ADC on channel
ADC_IN0 and sends the guitar signal to a DAC in standard I²S format at 48 kHz.
Both channels carry the same signed 16-bit sample in 32-bit slots. A slow
DC blocker removes the input circuit's bias before playback. The signal
bypasses the FIR. The FPGA generates the signal timing and all audio clocks.

| Switch | Down | Up |
| --- | --- | --- |
| SW0 | Mute (clocks continue) | Enable output |
| SW1 | Live ADC passthrough | 1 kHz / 2 kHz test pattern |

Keep the guitar quiet when starting the FPGA so the ADC can establish the
idle level. With the input circuit powered, ADC_IN0 should idle near 1.65 V.
Connect the DAC line output to a powered speaker or amplifier.

## Load through the Linux serial console

Keep the boot microSD inserted and start the stock DE10-Nano Linux image.
Connect the board's **UART** Mini-B port and attach **FT232R USB UART** to the
Ubuntu VM. This normally appears as `/dev/ttyUSB0`. The tutorial image's
USB OTG serial console (`/dev/ttyACM0`) also works. Close any terminal already
using the port. If necessary, grant your VM user access to that device with
`sudo setfacl -m u:"$USER":rw /dev/ttyUSB0`, substituting the actual device.

With the DAC wired as below and SW0 down, run from the workspace:

```sh
python3 audio-tone/uart-load.py /dev/ttyUSB0 --check
python3 audio-tone/uart-load.py /dev/ttyUSB0
```

The check should show `de10-nano.dtbo` and `operating`. If the board requests
a password, log in as root in a serial terminal at 115200 baud, then close the
terminal and retry. The loader uploads the compressed firmware over serial,
checks its hashes, and replaces the stock FPGA design while Linux runs. The
board's HDMI desktop stops during the swap. Once the loader reports that the
audio overlay is applied, put SW1 and SW0 up for the repeating tones. Put SW0
down to mute. Reboot Linux with the card still inserted to restore the stock
design and desktop.

To regenerate the serial-load files after a new Quartus build, run these
commands from `audio-tone`, with `quartus_cpf` and `dtc` on your `PATH`:

```sh
quartus_cpf -c -o bitstream_compression=on output_files/audio_tone.sof output_files/audio_tone_uart.rbf
dtc -@ -I dts -O dtb -o output_files/audio_tone_uart.dtbo audio_tone_uart.dts
```

## Build and load with USB-Blaster

1. From this directory, run `bash build.sh` with Quartus Prime Lite 22.1 and
   Cyclone V device support installed. Set `QUARTUS_ROOTDIR` if Quartus is
   installed somewhere other than the default in the script.
2. With the board powered off, prepare it for standalone FPGA testing. If
   Linux has been running, shut it down cleanly first. Remove the boot microSD
   while powered off so Linux cannot start and use the existing FPGA design.
   Set SW0 down.
3. Connect the USB-Blaster and power the board. In Quartus Programmer, select
   USB-Blaster in JTAG mode and use Auto Detect. Assign
   `output_files/audio_tone.sof` to the Cyclone V FPGA, enable
   **Program/Configure**, and click **Start**. This is temporary programming.
   To return to the normal Linux setup, power off, reinsert the microSD, and
   power back on.

## Wire and verify

Confirm the DAC's exact model first. The breakout must accept 3.3 V logic,
standard I²S as a clock slave, and 32-bit channel slots. Its documentation
determines supply voltage, whether to connect MCLK, and any mode straps or
register initialization. Use a shared ground. Wire with power off.

| Rev E GPIO 0 (JP1) physical pin | Connect to DAC | Expected signal |
| --- | --- | --- |
| 1 | BCLK / BCK | 3.072 MHz |
| 2 | LRCLK / LRCK / WS | 48 kHz, low for left |
| 3 | DIN / DATA IN | 16-bit PCM, MSB one clock after WS changes |
| 4 | MCLK / SCK, if required | 12.288 MHz, 256 × sample rate |
| 12 | GND | Common ground |

Frequencies are nominal. The PLL produces a sample rate of about
48,000.53 Hz with an exact 50 MHz board reference. Use the connector's pin-1
marking to orient the wiring. The table covers signal wires and ground.
Consult the breakout documentation for power and connect a line-level DAC
output to a suitable powered speaker or amplifier input.

Start at low amplifier volume with SW1 down and SW0 down. Flip SW0 up
and play the guitar. Flip SW0 down to mute. To test the output with the
generated tones, set SW1 up and SW0 up. Expect a repeating low beep,
quiet gap, high beep, and quiet gap. Each segment lasts 250 ms. The beeps
are 1 kHz and 2 kHz in both channels at roughly −24 dBFS. For a PCM5102A in three-wire mode,
hold SCK low and leave JP1 pin 4 disconnected. If you have a scope or logic
analyzer, check BCLK and LRCLK first.
If the clocks stop or the PLL loses lock, press and release FPGA KEY0 to
reset the audio PLL.

## RTL check

With Icarus Verilog installed, run:

```sh
iverilog -g2012 -s tone_i2s_tb -o /tmp/de10-tone-test tone_i2s.v tone_i2s_tb.sv
vvp /tmp/de10-tone-test
```

The testbench decodes the serial stream on BCLK rising edges and checks two
full sine periods, the one-bit I²S offset, both channel slots, and mute.

To simulate the ADC-to-I²S path as well, run:

```sh
iverilog -g2012 -s guitar_adc_tb -o /tmp/de10-guitar-test tone_i2s.v guitar_adc.v guitar_adc_tb.sv
vvp /tmp/de10-guitar-test
```
