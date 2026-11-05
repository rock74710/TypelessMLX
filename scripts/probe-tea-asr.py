#!/usr/bin/env python3
"""Probe a Qwen3-ASR-family model through mlx_audio: load, transcribe, time it.

Usage: python probe-tea-asr.py <model-dir-or-repo> <audio.wav> [...audio.wav]
"""
import re
import sys
import time

PRIVATE_USE = re.compile("[-]")


def main(argv):
    if len(argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    model_path, audios = argv[1], argv[2:]

    import mlx.core as mx
    from mlx_audio.stt.utils import load_model

    t0 = time.perf_counter()
    model = load_model(model_path)
    load_s = time.perf_counter() - t0
    print(f"[load] {load_s:.2f}s  peak_mem={mx.get_peak_memory()/2**30:.2f}GiB")

    for audio in audios:
        t0 = time.perf_counter()
        result = model.generate(audio)
        dur = time.perf_counter() - t0
        text = getattr(result, "text", str(result)).strip()
        marks = len(PRIVATE_USE.findall(text))
        print(f"[run] {dur:.2f}s private_use_chars={marks} text={PRIVATE_USE.sub('', text)!r}")
    print(f"[peak] {mx.get_peak_memory()/2**30:.2f}GiB")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
