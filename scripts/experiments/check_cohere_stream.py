"""Replay a mono 16 kHz PCM16 WAV through the packaged worker protocol."""
import base64
import json
import subprocess
import sys
import time
import wave
from pathlib import Path
import numpy as np

worker = Path(__file__).resolve().parents[1] / "cohere_worker.py"
with wave.open(sys.argv[2], "rb") as audio:
    assert (audio.getnchannels(), audio.getframerate(), audio.getsampwidth()) == (1, 16000, 2)
    x = np.frombuffer(audio.readframes(audio.getnframes()), dtype="<i2").astype("<f4") / 32768
child = subprocess.Popen([sys.executable, "-I", "-u", str(worker), sys.argv[1]],
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)


def receive():
    for line in child.stdout:
        if line.startswith("COHERE "):
            return json.loads(line[7:])
    raise RuntimeError("worker exited")


def send(**request):
    print(json.dumps(request), file=child.stdin, flush=True)
    return receive()


def replay(samples, stream):
    times = []
    partials = 0
    for i in range(0, len(samples), 3840):
        start = time.monotonic()
        block = samples[i:i + 3840]
        final = i + 3840 >= len(samples)
        response = send(stream=stream, pcm=base64.b64encode(block).decode(), final=final)
        text = response["text"]
        times.append((time.monotonic() - start) * 1000)
        partials += bool(text) and not final
    print(stream, "requests", len(times), "nonempty previews", partials,
          "p50/p95 ms", np.round(np.percentile(times, [50, 95]), 1), "final", text)
    assert partials
    return text


try:
    assert receive()["ready"]
    baseline = send(path=sys.argv[2])["text"]
    print("baseline", baseline)
    assert replay(x, "one") == baseline
    assert "error" in send(stream="bad", pcm="!!!", final=False)
    assert send(stream="old", pcm=base64.b64encode(x[:3840]).decode(), final=False).get("text") is not None
    assert send(stream="new", pcm="", final=True)["text"] == ""
    double = replay(np.concatenate((x, np.zeros(16000, dtype="<f4"), x)), "two")
    assert double.count("語音辨識") == 2
finally:
    child.stdin.close()
    child.wait(timeout=20)
