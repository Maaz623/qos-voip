# Audio input: reads an 8 kHz, mono, 16-bit WAV and yields 160-sample (20 ms) frames.
#
# Convert your audio once, outside Python, so every run uses identical samples:
#   ffmpeg -i input.mp3 -ar 8000 -ac 1 -sample_fmt s16 samples/speech_8k.wav
import sys
import wave

import numpy as np

from src.config import SAMPLE_RATE, SAMPLES_PER_FRAME


class WavFormatError(Exception):
    pass


def read_wav(path: str) -> np.ndarray:
    """Return the whole file as an int16 array, after checking the format."""
    try:
        with wave.open(path, "rb") as w:
            channels, width, rate = w.getnchannels(), w.getsampwidth(), w.getframerate()
            if channels != 1:
                raise WavFormatError(f"{path}: need mono, got {channels} channels")
            if width != 2:
                raise WavFormatError(f"{path}: need 16-bit samples, got {8 * width}-bit")
            if rate != SAMPLE_RATE:
                raise WavFormatError(f"{path}: need {SAMPLE_RATE} Hz, got {rate} Hz")
            data = w.readframes(w.getnframes())
    except (wave.Error, EOFError) as e:               # not a PCM WAV, or truncated
        raise WavFormatError(f"{path}: {e}") from e
    return np.frombuffer(data, dtype="<i2").astype(np.int16)


def frames(path: str):
    """Yield consecutive 160-sample int16 frames; the last one is padded with zeros."""
    samples = read_wav(path)
    for start in range(0, len(samples), SAMPLES_PER_FRAME):
        frame = samples[start:start + SAMPLES_PER_FRAME]
        if len(frame) < SAMPLES_PER_FRAME:
            frame = np.pad(frame, (0, SAMPLES_PER_FRAME - len(frame)))
        yield frame


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else "samples/speech_8k.wav"
    n = sum(1 for _ in frames(path))
    print(f"{path}: {n} frames, {n * 20 / 1000:.2f} s")