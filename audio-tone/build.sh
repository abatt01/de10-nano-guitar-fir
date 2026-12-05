#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
quartus_root=${QUARTUS_ROOTDIR:-$HOME/intelFPGA_lite/22.1std/quartus}
"$quartus_root/bin/quartus_sh" --flow compile audio_tone
