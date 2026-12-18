"""Run with the Cohere environment. No inference, microphone or downloads."""
import base64
import runpy
from pathlib import Path
import numpy as np

ns = runpy.run_path(str(Path(__file__).parents[1] / "cohere_worker.py"))
engine = ns["IncrementalASR"](lambda x: str(len(x)))


def packet(samples, name="a", final=False):
    return engine.push(dict(stream=name, final=final,
                            pcm=base64.b64encode(np.asarray(samples, dtype="<f4"))))


assert packet([0.1] * 3840) == "3840"
assert packet([0.2] * 257, final=True) == "4097"
assert packet([0.2]) == "1"
assert packet([], name="b", final=True) == ""
for samples in [[np.nan], [0.1] * 64001]:
    try:
        packet(samples)
    except ValueError:
        engine.reset()
    else:
        raise AssertionError("invalid PCM accepted")
for _ in range(3):
    packet([0.1] * 64000)
try:
    packet([0.1] * 64000)
except ValueError as exc:
    assert "boundary" in str(exc)
else:
    raise AssertionError("expected WAV fallback for uninterrupted speech")
print("tail, reset, malformed PCM, backlog and 15 s limit passed")
