"""Local JSON-lines worker. Keep recordings and model access offline."""
import base64
import json

import numpy as np
import os
import sys

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"

from mlx_audio.stt import load
from opencc import OpenCC


def reply(**message):
    print("COHERE " + json.dumps(message), flush=True)


class IncrementalASR:
    """Commit at quiet boundaries. Re-decode only the current utterance."""
    rate = 16000

    def __init__(self, decode):
        self.decode = decode
        self.reset()

    def reset(self):
        self.stream = None
        self.audio = np.empty(0, dtype=np.float32)
        self.committed = ""

    def push(self, request):
        if self.stream != request["stream"]:
            self.reset()
            self.stream = request["stream"]
        pcm = np.frombuffer(base64.b64decode(request["pcm"], validate=True), dtype="<f4")
        if pcm.size > self.rate * 4 or not np.isfinite(pcm).all():
            raise ValueError("invalid PCM")
        self.audio = np.concatenate((self.audio, pcm))
        if self.audio.size > 15 * self.rate:
            # Never cut through a word to enforce a window. Revert to the WAV.
            raise ValueError("no quiet boundary")
        final = request["final"]
        if not final and self.audio.size >= self.rate * 3:
            # Search the last second for a sustained 320 ms pause.
            n = self.rate // 50
            frames = self.audio[-self.rate:].reshape(-1, n)
            quiet = np.mean(frames ** 2, axis=1) < 1e-6
            pauses = np.flatnonzero(np.convolve(quiet.astype(int), np.ones(16), "valid") == 16)
            if pauses.size:
                cut = self.audio.size - self.rate + (int(pauses[-1]) + 8) * n
                segment = self.audio[:cut]
                if np.max(np.abs(segment)) > 0.001:
                    text = self.decode(segment)
                    if not text:
                        raise ValueError("empty segment")
                    self.committed += text
                self.audio = self.audio[cut:]
        # Keep only a short pre-roll after a committed pause. Long leading
        # silence can change decoder output even for identical speech.
        if self.committed:
            voiced = np.flatnonzero(np.abs(self.audio) > 0.001)
            start = int(voiced[0]) if voiced.size else self.audio.size
            self.audio = self.audio[max(0, start - self.rate // 10):]
        tail = ""
        if self.audio.size and np.max(np.abs(self.audio)) > 0.001:
            tail = self.decode(self.audio)
            if final and not tail:
                raise ValueError("empty tail")
        result = self.committed + tail
        if final:
            self.reset()
        return result


def main():
    model = load(sys.argv[1])
    converter = OpenCC("s2tw")

    def decode(source):
        result = model.generate(source, language="zh", transcript_mode="verbatim",
                                word_timestamps=False)
        return converter.convert(result.text).strip()

    incremental = IncrementalASR(decode)
    reply(ready=True)
    for line in sys.stdin:
        try:
            request = json.loads(line)
            if "stream" in request:
                reply(text=incremental.push(request))
            else:
                incremental.reset()
                reply(text=decode(request["path"]))
        except Exception:  # isolate failed requests without logging private text
            incremental.reset()
            reply(error="Cohere 無法辨識這段錄音，可從歷史重試")


if __name__ == "__main__":
    main()
