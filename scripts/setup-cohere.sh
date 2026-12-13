#!/bin/bash
set -euo pipefail
[[ $(uname -m) == arm64 ]] || { echo 'Cohere MLX 需要 Apple Silicon' >&2; exit 1; }
command -v uv >/dev/null || { echo '請先安裝 uv' >&2; exit 1; }
runtime="$HOME/.local/share/typelessmlx/cohere-mlx"
if [[ ! -x "$runtime/bin/python" ]]; then
    uv venv --python 3.12 "$runtime"
fi
uv pip install --python "$runtime/bin/python" mlx-audio==0.6.10 mlx==0.32.5 \
    transformers==5.27.1 opencc-python-reimplemented==0.1.7
"$runtime/bin/python" -I - <<'PY'
from pathlib import Path
from huggingface_hub import snapshot_download

print(snapshot_download(
    "mlx-community/cohere-transcribe-2.0-8bit",
    revision="062c60e1cbad7fdb2591235b569fb8ba6b709f8b",
    cache_dir=Path.home()/".cache/huggingface/hub",
    allow_patterns=["*.json", "*.safetensors", "*.jinja"],
))
PY
