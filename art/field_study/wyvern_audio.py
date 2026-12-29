"""Prepare three short mono hit reactions from an isolated Sound take."""

import sys
from pathlib import Path
from scipy.io import wavfile
from scipy import signal
import numpy as np

rate = 44100


def bank(path):
    sr, raw = wavfile.read(path)
    assert sr == 48000 and raw.shape == (307200, 2)
    sig = raw.astype(float).mean(axis=1) / 32768
    cuts = [
        sig[round(sr * a) : round(sr * b)]
        for a, b in [(0.076, 1.37), (2.565, 3.53), (4.334, 5.83)]
    ]
    for n, (pitch, weight, seconds) in enumerate(
        [(0.78, 0.85, 1.36), (0.78, 0.72, 1.14), (1.04, 0.12, 1.24)]
    ):
        size = round(seconds * rate)
        x = np.arange(size) * sr / rate

        def play(idx, speed, advance=0):
            return np.interp(
                x * speed + sr * advance,
                np.arange(len(cuts[idx])),
                cuts[idx],
                left=0,
                right=0,
            )

        # A lower resonant layer anchors the first two sharper cries.
        body = play(n, pitch)
        tail = play(2 if n < 2 else 0, 0.95 if n < 2 else 0.68, 0.12 if n < 2 else 0)
        mix = body + weight * tail
        mix += 0.26 * play(2, 0.78, 0.20)
        filt = signal.butter(2, [62, 7900], fs=rate, btype="bandpass", output="sos")
        mix = signal.sosfilt(filt, mix)
        mix[:264] *= np.linspace(0, 1, 264) ** 2
        mix[-8800:] *= np.cos(np.linspace(0, np.pi / 2, 8800)) ** 2
        mix = np.tanh(mix / max(0.01, np.sqrt(np.mean(mix**2))) * 0.30)
        mix *= min(0.85 / max(abs(mix)), 0.164 / np.sqrt(np.mean(mix**2)))
        yield np.rint(mix * 32767).astype("<i2")


if __name__ == "__main__":
    for n, s in enumerate(bank(sys.argv[1]), 1):
        p = Path(sys.argv[2]) / f"wyvern_hurt_{n:02}.wav"
        wavfile.write(p, rate, s)
        print(
            p.name,
            len(s) / rate,
            "RMS/Peak dB",
            np.round(
                20
                * np.log10(
                    [
                        np.sqrt(np.mean(s.astype(float) ** 2)) / 32768,
                        max(abs(s)) / 32768,
                    ]
                ),
                1,
            ),
        )
