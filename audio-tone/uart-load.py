#!/usr/bin/env python3
"""Upload and load the PCM5102A tone test through the DE10-Nano Linux console."""

import argparse
import base64
import hashlib
import io
import os
from pathlib import Path
import re
import select
import secrets
import sys
import tarfile
import termios
import time


def read_until(serial, pattern, timeout):
    deadline = time.monotonic() + timeout
    output = bytearray()
    handled_query = 0
    while time.monotonic() < deadline:
        if not select.select([serial], [], [], max(0, deadline - time.monotonic()))[0]:
            break
        chunk = serial.read(4096)
        if not chunk:
            raise RuntimeError("The serial connection closed.")
        output.extend(chunk)
        # The stock login profile probes terminal dimensions with a cursor query.
        for query in re.finditer(rb"\x1b\[6n", output):
            if query.end() > handled_query:
                write(serial, b"\x1b[24;80R")
                handled_query = query.end()
        match = pattern.search(output)
        if match:
            return bytes(output[:match.start()]), match.group(match.lastindex)
    tail = bytes(output[-500:]).decode(errors="replace").strip()
    raise RuntimeError(f"No expected reply from the Linux console. Last output: {tail or '(none)'}")


def command(serial, shell, timeout=10):
    token = "DAC_" + secrets.token_hex(8)
    # Split the marker in the command so an echoed command cannot match it.
    marker = re.compile(rb"\r?\n" + token.encode() + rb"=([0-9]+)\r?\n")
    message = f"( {shell} ); printf '\\n%s%s=%s\\n' DAC_ {token[4:]} \"$?\"\r"
    write(serial, message.encode())
    output, status = read_until(serial, marker, timeout)
    lines = output.decode(errors="replace").splitlines()
    lines = [line for line in lines if message[:45].strip() not in line]
    reply = "\n".join(lines).strip()
    if status != b"0":
        raise RuntimeError(f"Board command exited with status {status.decode()}.\n{reply}")
    return reply


def write(serial, data):
    remaining = memoryview(data)
    while remaining:
        sent = serial.write(remaining)
        if not sent:
            raise RuntimeError("The serial connection stopped accepting data.")
        remaining = remaining[sent:]


def login(serial, wait_for_boot):
    prompt = re.compile(rb"(?:^|[\r\n])(?!Last login:)(?:[\w.-]+ )?(login:|Password:)|(# |\$ )", re.IGNORECASE)
    if wait_for_boot:
        print("Listening for the Linux login prompt before sending anything…", flush=True)
        boot_prompt = re.compile(rb"(?:^|[\r\n])(?!Last login:)(?:[\w.-]+ )?(login:)", re.IGNORECASE)
        _, kind = read_until(serial, boot_prompt, 120)
    else:
        write(serial, b"\r")
        _, kind = read_until(serial, prompt, 10)
    if kind.lower() == b"login:":
        write(serial, b"root\r")
        authenticated = re.compile(rb"(?:^|[\r\n])(Password:)|(# |\$ )", re.IGNORECASE)
        _, kind = read_until(serial, authenticated, 10)
    if kind != b"# ":
        raise RuntimeError("Open the serial terminal, log in as root, then close the terminal and retry.")


def payload():
    here = Path(__file__).resolve().parent
    images = here / "output_files"
    paths = [images / "audio_tone_uart.rbf", images / "audio_tone_uart.dtbo",
             here / "load-on-board.sh", here.parent / "sw" / "fpga_irqs_off.c"]
    package = io.BytesIO()
    with tarfile.open(fileobj=package, mode="w:gz") as archive:
        checksums = []
        for path in paths:
            data = path.read_bytes()
            checksums.append(f"{hashlib.sha256(data).hexdigest()}  {path.name}\n")
            entry = tarfile.TarInfo(path.name)
            entry.size = len(data)
            archive.addfile(entry, io.BytesIO(data))
        manifest = "".join(checksums).encode()
        entry = tarfile.TarInfo("payload.sha256")
        entry.size = len(manifest)
        archive.addfile(entry, io.BytesIO(manifest))
    return base64.b64encode(package.getvalue())


def upload(serial, encoded):
    remote = "/tmp/audio-tone-" + secrets.token_hex(8)
    command(serial, f"mkdir -m 700 {remote}")
    try:
        print(f"Uploading {len(encoded) // 1024} KiB over serial…", flush=True)
        for offset in range(0, len(encoded), 2000):
            block = encoded[offset:offset + 2000].decode()
            command(serial, f"printf '%s' '{block}' >> {remote}/payload.b64")
        print("Transfer finished. Checking the firmware and loading the audio FPGA…", flush=True)
        print(command(serial,
                      f"set -e; cd {remote}; base64 -d payload.b64 > payload.tar.gz; "
                      "tar -xzf payload.tar.gz; sh load-on-board.sh", 90))
    finally:
        try:
            command(serial, f"rm -r {remote}", 3)
        except (OSError, RuntimeError):
            print(f"Temporary files may remain at {remote} on the board.", file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", help="serial device, e.g. /dev/ttyUSB0 or /dev/ttyACM0")
    parser.add_argument("--check", action="store_true", help="read the current FPGA state without loading audio")
    parser.add_argument("--wait-for-boot", action="store_true", help="listen for Linux login during a restart")
    args = parser.parse_args()
    encoded = None if args.check else payload()

    with open(args.port, "r+b", buffering=0) as device:
        fd = device.fileno()
        saved = termios.tcgetattr(fd)
        try:
            settings = termios.tcgetattr(fd)
            settings[0] = settings[1] = settings[3] = 0
            settings[2] = termios.CS8 | termios.CLOCAL | termios.CREAD
            settings[4] = settings[5] = termios.B115200
            settings[6][termios.VMIN] = 1
            settings[6][termios.VTIME] = 0
            termios.tcsetattr(fd, termios.TCSANOW, settings)
            login(device, args.wait_for_boot)
            print("Serial root shell is ready. Checking FPGA state…", flush=True)
            print(command(device, "set -e; uname -n; ls -A /sys/kernel/config/device-tree/overlays; "
                                  "cat /sys/class/fpga_manager/fpga0/state"), flush=True)
            if encoded is not None:
                upload(device, encoded)
        finally:
            termios.tcsetattr(fd, termios.TCSANOW, saved)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, termios.error) as error:
        sys.exit(str(error))
