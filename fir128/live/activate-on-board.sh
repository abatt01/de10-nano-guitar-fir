#!/bin/sh
set -eu
overlays=/sys/kernel/config/device-tree/overlays
manager=/sys/class/fpga_manager/fpga0/state
firmware=/proc/device-tree/soc/base-fpga-region/firmware-name
boot=/proc/sys/kernel/random/boot_id
old=guitar_shared_i2s
new=live_guitar_clock

verify_overlay() {
    test "$(ls -A "$overlays")" = "$1" &&
    test "$(cat "$overlays/$1/status")" = applied &&
    test "$(cat "$manager")" = operating &&
    test "$(tr -d '\000' < "$firmware")" = "$1.rbf"
}
apply_overlay() {
    mkdir "$overlays/$1" && printf '%s\n' "$1.dtbo" > "$overlays/$1/path"
}

if ! verify_overlay "$old"; then
    printf 'Start with the verified guitar_shared_i2s FPGA image applied.\n' >&2
    exit 1
fi
test "$(cat "$overlays/$old/path")" = "$old.dtbo"
test -s "/lib/firmware/$old.dtbo"
test -s "/lib/firmware/$old.rbf"
before=$(cat "$boot")
sha256sum -c firmware.sha256
for file in "$new.rbf" "$new.dtbo"; do
    dest=/lib/firmware/$file
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        test ! -L "$dest" && cmp -s "$file" "$dest" || exit 1
    else
        (
            stage=$(mktemp /lib/firmware/.live-guitar.XXXXXX)
            trap 'rm -f "$stage"' EXIT
            cp "$file" "$stage"
            chmod 0644 "$stage"
            ln "$stage" "$dest"
        )
    fi
done

rmdir "$overlays/$old"
if apply_overlay "$new" && verify_overlay "$new"; then
    test "$(cat "$boot")" = "$before"
    printf 'Live guitar FPGA image applied on the current Linux boot.\n'
else
    if [ -d "$overlays/$new" ]; then rmdir "$overlays/$new"; fi
    apply_overlay "$old" && verify_overlay "$old" || {
        printf 'Could not restore the previous guitar FPGA image.\n' >&2
        exit 2
    }
    printf 'Live guitar load failed. The speaker passthrough image was restored.\n' >&2
    exit 1
fi
