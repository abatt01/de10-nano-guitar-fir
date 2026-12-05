#!/usr/bin/env python3
"""Generate a deterministic, guitar-like 16-second waveform demo."""
import random
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from guitar import RATE, write_wav

FRETS = (
    (82.41, 110.00, 146.83, 196.00, 246.94, 329.63),
    (130.81, 164.81, 196.00, 261.63, 329.63),
    (98.00, 123.47, 146.83, 196.00, 246.94, 392.00),
    (146.83, 220.00, 293.66, 369.99),
)


def main():
    destination = Path(sys.argv[1])
    destination.mkdir(parents=True, exist_ok=True)
    rng = random.Random(128)
    track = [0.0] * (16 * RATE)
    for chord in range(16):
        start = chord * RATE
        for string, frequency in enumerate(FRETS[chord % len(FRETS)]):
            start_string = start + string * 205
            delay = round(RATE / frequency)
            ring = [rng.uniform(-1, 1) for _ in range(delay)]
            for n in range(min(int(1.25 * RATE), len(track) - start_string)):
                i = n % delay
                value = ring[i]
                track[start_string + n] += value * (1 - n / (1.25 * RATE))
                ring[i] = 0.498 * (value + ring[(i + 1) % delay])
    scale = 30000 / max(map(abs, track))
    pcm = struct.pack(f"<{len(track)}h", *(round(x * scale) for x in track))
    (destination / "waveform-demo.s16le").write_bytes(pcm)
    write_wav(destination / "waveform-demo.wav", pcm)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: demo.py output-directory")
    main()
