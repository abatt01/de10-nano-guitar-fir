#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$here/../.." && pwd)
quartus=${QUARTUS_ROOTDIR:-$HOME/intelFPGA_lite/22.1std/quartus}
out=$root/fir128/build/live-hdmi-effects
component=$out/ip/guitar_display
vendor=${DE10_SYSTEM_CD:-$root/cd}/Demonstrations/SoC_FPGA
ghrd=${GHRD_DIR:-$vendor/DE10_NANO_SoC_GHRD}
hdmi=$vendor/DE10_NANO_SoC_FB
mkdir -p "$component"
cp "$ghrd"/{DE10_NANO_SoC_GHRD.qpf,DE10_NANO_SOC_GHRD.sdc} "$out/"
cat "$here/clock-crossings.sdc" >> "$out/DE10_NANO_SOC_GHRD.sdc"
cp -r "$ghrd"/ip/{altsource_probe,debounce,edge_detect} "$out/ip/"
cp -r "$hdmi/ip/intr_capturer" "$out/ip/"
cp "$hdmi"/{I2C_HDMI_Config,I2C_Controller,I2C_WRITE_WDATA}.v "$out/"
cp "$here"/{guitar_display.v,guitar_display_hw.tcl,stream_fir.v,guitar_effects.v} "$component/"
cp "$root"/audio-tone/{guitar_adc,tone_i2s}.v "$component/"
cp "$root/fir128/ip/fir128/coeff.hex" "$component/"
tr -d '\r' < "$ghrd/soc_system.qsys" > "$out/soc_system.qsys"
patch --batch --forward --fuzz=0 "$out/soc_system.qsys" "$root/fir128/ghrd-22.1.patch"
python3 "$here/prepare.py" "$root" "$ghrd" "$out"
cd "$out"
dtc -@ -I dts -O dtb -o live_guitar_effects.dtbo "$here/live-guitar.dts"
"$quartus/sopc_builder/bin/qsys-generate" soc_system.qsys --synthesis=VERILOG --search-path="${component}/*,ip/**/*,\$"
"$quartus/bin/quartus_sh" --flow compile DE10_NANO_SoC_GHRD
"$quartus/bin/quartus_cpf" -c -o bitstream_compression=on output_files/DE10_NANO_SoC_GHRD.sof live_guitar_effects.rbf
sha256sum live_guitar_effects.rbf live_guitar_effects.dtbo > firmware.sha256
