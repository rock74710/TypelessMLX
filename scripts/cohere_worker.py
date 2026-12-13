"""Local JSON-lines worker. Keep recordings and model access offline."""
import json
import os
import sys

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"

from mlx_audio.stt import load
from opencc import OpenCC


def reply(**message):
    print("COHERE " + json.dumps(message), flush=True)


def main():
    model = load(sys.argv[1])
    converter = OpenCC("s2tw")
    reply(ready=True)
    for line in sys.stdin:
        try:
            result = model.generate(
                json.loads(line)["path"],
                language="zh",
                transcript_mode="verbatim",
                word_timestamps=False,
            )
            reply(text=converter.convert(result.text).strip())
        except Exception:  # noqa: BLE001 - isolate failed requests without logging private text
            reply(error="Cohere 無法辨識這段錄音，可從歷史重試")


if __name__ == "__main__":
    main()
