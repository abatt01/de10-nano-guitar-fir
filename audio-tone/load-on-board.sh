#!/bin/sh
set -eu

ov=/sys/kernel/config/device-tree/overlays
manager=/sys/class/fpga_manager/fpga0/state
stock=de10-nano.dtbo
demo=audio_tone_uart

fail() { printf '%s\n' "$*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || fail 'Log in on the board as root.'
case $(uname -r) in
    4.1.33-ltsi-altera*) ;;
    *) fail 'This loader requires the tutorial Linux image.' ;;
esac
[ "$(ls -A "$ov")" = "$stock" ] || fail 'Expected the stock FPGA overlay. Reboot from stock before loading audio.'
[ "$(cat "$ov/$stock/status")" = applied ] && [ "$(cat "$ov/$stock/path")" = "$stock" ] || fail 'Unexpected stock overlay state.'
[ "$(cat "$manager")" = operating ] || fail 'FPGA manager is not operating.'
[ -s /media/FAT/de10-nano.rbf ] && [ -s "/lib/firmware/$stock" ] || fail 'Stock firmware is unavailable for reboot.'
systemctl is-enabled --quiet de10-nano-fpga-init.service || fail 'Stock FPGA startup service is disabled.'

sha256sum -c payload.sha256
gcc -O2 -Wall -Wextra -D_FILE_OFFSET_BITS=64 fpga_irqs_off.c -o fpga_irqs_off
for file in "$demo.rbf" "$demo.dtbo"; do
    dest=/lib/firmware/$file
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        [ ! -L "$dest" ] && cmp -s "$file" "$dest" || fail "Different firmware already exists at $dest."
    else
        (
            tmp=$(mktemp /lib/firmware/.audio-tone-uart.XXXXXX)
            trap 'rm -f "$tmp"' EXIT
            cp "$file" "$tmp"
            chmod 0644 "$tmp"
            ln "$tmp" "$dest"
        )
    fi
done

boot_id=$(cat /proc/sys/kernel/random/boot_id)
printf 'Loading audio FPGA from the stock design. Linux boot ID: %s\n' "$boot_id"
systemctl stop de10-nano-xfce-init.service de10-nano-fpga-leds.service de10-nano-fftsw-init.service
if [ -d /sys/module/fft_driver ]; then rmmod fft_driver; fi

# Detach the GPIO consumers before the stock overlay deletes their GPIO controllers.
for name in leds keys; do
    case $name in leds) driver=leds-gpio ;; keys) driver=gpio-keys ;; esac
    path=/sys/bus/platform/drivers/$driver
    device=soc:base-fpga-region:$name
    if [ -L "$path/$device" ]; then printf '%s\n' "$device" > "$path/unbind"; fi
done
rmdir "$ov/$stock"
./fpga_irqs_off

mkdir "$ov/$demo"
printf '%s\n' "$demo.dtbo" > "$ov/$demo/path"
[ "$(cat "$ov/$demo/status")" = applied ] && [ "$(cat "$manager")" = operating ] || fail 'The audio FPGA did not come up.'
firmware=/proc/device-tree/soc/base-fpga-region/firmware-name
[ "$(tr -d '\000' < "$firmware")" = "$demo.rbf" ] || fail 'Unexpected active FPGA image.'
printf 'Audio overlay applied, FPGA operating. Linux boot ID: %s\n' "$(cat /proc/sys/kernel/random/boot_id)"
printf 'Set SW1 up and SW0 up for the repeating low and high tones.\n'
