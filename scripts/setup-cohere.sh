#!/bin/bash
set -euo pipefail
[[ $(uname -m) == arm64 ]] || { echo 'Cohere MLX 需要 Apple Silicon' >&2; exit 1; }
runtime="$HOME/.local/share/typelessmlx/cohere-mlx"
echo "階段：準備安裝工具"
if ! command -v uv >/dev/null; then
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    curl --fail --location --silent --show-error --retry 2 --connect-timeout 20 \
        --proto '=https' --proto-redir '=https' \
        https://github.com/astral-sh/uv/releases/download/0.14.0/uv-aarch64-apple-darwin.tar.gz \
        -o "$tmp/uv.tar.gz"
    digest=$(shasum -a 256 "$tmp/uv.tar.gz" | cut -d ' ' -f1)
    [[ "$digest" == 9f29a3f22aff771cb5695eb5e3f77e359177e6d09ea0278b0aa3928ec6b63fb1 ]] || exit 2
    tar -xzf "$tmp/uv.tar.gz" -C "$tmp" uv-aarch64-apple-darwin/uv
    export PATH="$tmp/uv-aarch64-apple-darwin:$PATH"
fi
echo "階段：安裝 Python 與 MLX 執行環境"
if [[ ! -x "$runtime/bin/python" ]]; then
    uv venv --python 3.12 "$runtime"
fi
uv pip install --python "$runtime/bin/python" mlx-audio==0.6.10 mlx==0.32.5 \
    transformers==5.27.1 opencc-python-reimplemented==0.1.7
"$runtime/bin/python" -I -u - <<'PY'
import hashlib
from pathlib import Path
from huggingface_hub import hf_hub_download, snapshot_download
from mlx_audio.stt import load
from opencc import OpenCC

print("階段：下載 Cohere 2B 模型（約 2.57 GB）")
source = dict(
    repo_id="mlx-community/cohere-transcribe-2.0-8bit",
    revision="062c60e1cbad7fdb2591235b569fb8ba6b709f8b",
    cache_dir=Path.home()/".cache/huggingface/hub",
    token=False,
)
snapshot = Path(snapshot_download(**source, allow_patterns=["*.json", "*.safetensors", "*.jinja"]))
print("階段：驗證模型完整性")
def verified():
    with (snapshot / "model.safetensors").open("rb") as weights:
        return hashlib.file_digest(weights, "sha256").hexdigest() == "e9b0b6e871d69f3a79567a335775d1db33cf88c5cfec6f90f2f0f2bdb43f8571"

if not verified():
    print("階段：重新下載損壞的權重")
    hf_hub_download(**source, filename="model.safetensors", force_download=True)
    if not verified():
        raise RuntimeError("Cohere model checksum mismatch")
