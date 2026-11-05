#!/usr/bin/env python3
"""
TypelessMLX - Persistent MLX Whisper transcription server.
Communicates via newline-delimited JSON over stdin/stdout (JSON-RPC style).
"""
import argparse
import functools
import gc
import sys
import json
import os
import platform
import re
import shutil
import tempfile
from pathlib import Path
import traceback

from model_validation import (
    MODEL_MANIFEST,
    ModelValidationError,
    cache_snapshot_path,
    check_ready_marker,
    find_ready_remote_path,
    local_model_spec,
    load_model_manifest,
    model_cache_size,
    read_conversion_provenance,
    read_quantization_provenance,
    ready_marker_data,
    remote_model_spec,
    publish_staged_artifact,
    validate_and_mark,
    verify_files,
)

_HESITATION_RE = re.compile(
    r'(?<![^\s，。！？、])(?:呃+|嗯+|啊+|哦+|喔+|哎+)(?=[,，。！？、\s]|$)',
    re.UNICODE
)


# TEA-ASR-1.1 rewrites simplified-character tokens as Traditional Chinese and
# marks 1,161 of them with a trailing Unicode private-use character.  The
# tokenizer does not always strip those marks, so they must never reach the
# pasted text.
_PRIVATE_USE_RE = re.compile("[-]")


def strip_private_use(text: str) -> str:
    return _PRIVATE_USE_RE.sub("", text)


_MISTRAL_PATCH_FLAG = "_typelessmlx_drops_fix_mistral_regex"


def patch_transformers_mistral_kwarg(backend=None) -> bool:
    """Make transformers tolerate a tokenizer config that sets fix_mistral_regex.

    TEA-ASR's tokenizer_config.json carries that Mistral-only flag.  transformers
    5.3.0 then passes it to its own helper both explicitly and through **kwargs,
    which raises TypeError before any audio is read.  The flag does not apply to
    this model family, so dropping it is safe.  Returns True when the wrapper is
    installed by this call.
    """
    if backend is None:
        try:
            from transformers import tokenization_utils_tokenizers as backend_module

            backend = backend_module.TokenizersBackend
        except (ImportError, AttributeError):
            return False

    original_init = backend.__init__
    if getattr(original_init, _MISTRAL_PATCH_FLAG, False):
        return False

    @functools.wraps(original_init)
    def init_without_mistral_flag(self, *args, **kwargs):
        kwargs.pop("fix_mistral_regex", None)
        return original_init(self, *args, **kwargs)

    setattr(init_without_mistral_flag, _MISTRAL_PATCH_FLAG, True)
    backend.__init__ = init_without_mistral_flag
    return True


def strip_hesitations(text: str) -> str:
    text = _HESITATION_RE.sub('', text)
    text = re.sub(r'[，、]\s*[，、]', '，', text)   # collapse duplicate punctuation
    text = re.sub(r'^\s*[，。、！？]\s*', '', text)   # strip leading punctuation
    return text.strip()

_TRANSCRIPTION_PROMPT = "請以繁體中文忠實輸出語音辨識原文，保留語氣詞，不改寫或補上標點。"


def ensure_trailing_punctuation(text: str) -> str:
    """若文字結尾沒有標點符號，補上句號。"""
    if text and text[-1] not in '。？！…」』':
        return text + '。'
    return text

# Prefer the validated local Breeze 8-bit artifact.  Keep the original FP16
# directory and the existing HF repo as compatibility fallbacks so an
# installation that predates the quantized artifact keeps working.
BREEZE_8BIT_MODEL = os.path.expanduser(
    "~/.local/share/typelessmlx/models/breeze-asr-25-mlx-8bit"
)
BREEZE_FP16_MODEL = os.path.expanduser(
    "~/.local/share/typelessmlx/models/breeze-asr-25-mlx"
)
BREEZE_REMOTE_MODEL = "schsu/breeze-asr-25-mlx"
DEFAULT_MODEL = BREEZE_8BIT_MODEL
FALLBACK_MODEL = BREEZE_REMOTE_MODEL


def _is_usable_model(path: str) -> bool:
    expanded = Path(path).expanduser()
    if expanded.resolve() == Path(BREEZE_8BIT_MODEL).expanduser().resolve():
        return _local_breeze_ready(str(expanded), "breeze-8bit")
    if expanded.resolve() == Path(BREEZE_FP16_MODEL).expanduser().resolve():
        return _local_breeze_ready(str(expanded), "breeze-fp16")
    if expanded.resolve() == _tea_q5_path().resolve():
        return _tea_q5_ready(expanded)
    for model_id, spec in _MODEL_MANIFEST["models"].items():
        cached = cache_snapshot_path(spec["repo_id"], spec["revision"])
        if expanded.resolve() == cached.resolve():
            return _remote_ready(model_id, expanded)
    return False


def running_on_apple_silicon() -> bool:
    machine = platform.machine() or ""
    return sys.platform == "darwin" and machine.lower().startswith("arm")


def send(data: dict):
    print(json.dumps(data, ensure_ascii=False), flush=True)


_MODEL_MANIFEST = load_model_manifest()
_BREEZE_SOURCE = _MODEL_MANIFEST["conversion_sources"]["breeze-asr-25-canonical"]
_BREEZE_REMOTE_SPEC = _MODEL_MANIFEST["models"]["breeze-asr-25"]
_TEA_Q5_MODEL_ID = "tea-asr-11-q5"
_TEA_Q5_SPEC = local_model_spec(_TEA_Q5_MODEL_ID)


def _tea_q5_path() -> Path:
    return Path(_TEA_Q5_SPEC["path"]).expanduser()


def _tea_q5_source_spec() -> dict:
    source = remote_model_spec(_TEA_Q5_SPEC["source_model_id"])
    if (
        source["repo_id"] != _TEA_Q5_SPEC["source_repo_id"]
        or source["revision"] != _TEA_Q5_SPEC["source_revision"]
    ):
        raise ModelValidationError("TEA Q5 source does not match the pinned BF16 model")
    return source


def _tea_q5_ready(path: str | Path) -> bool:
    return check_ready_marker(
        model_id=_TEA_Q5_MODEL_ID,
        model_path=path,
        revision=_TEA_Q5_SPEC["revision"],
        files=_TEA_Q5_SPEC["required_files"],
    )[0]


def _validate_tea_q5_config(path: Path) -> None:
    try:
        config = json.loads((path / "config.json").read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ModelValidationError(f"TEA Q5 config is missing or invalid: {exc}") from exc

    expected_quantization = _TEA_Q5_SPEC["quantization"]
    if config.get("model_type") != "qwen3_asr" or config.get("dtype") != expected_quantization["dtype"]:
        raise ModelValidationError("TEA Q5 config has the wrong model type or dtype")
    for key in ("quantization", "quantization_config"):
        if config.get(key) != {
            "bits": expected_quantization["bits"],
            "group_size": expected_quantization["group_size"],
            "mode": expected_quantization["mode"],
        }:
            raise ModelValidationError(f"TEA Q5 config has unsupported {key}")


def _breeze_local_revision(kind: str) -> str:
    source_revision = (
        _BREEZE_REMOTE_SPEC["revision"] if kind == "breeze-8bit" else _BREEZE_SOURCE["revision"]
    )
    return f"local:{kind}:{source_revision}"


def _local_marker_files(kind: str) -> dict[str, dict]:
    manifest_file = "quantization_manifest.json" if kind == "breeze-8bit" else "conversion_manifest.json"
    return {
        "config.json": {},
        "weights.safetensors": {},
        manifest_file: {},
    }


def _local_breeze_ready(path: str, kind: str) -> bool:
    return check_ready_marker(
        model_id="breeze-asr-25",
        model_path=path,
        revision=_breeze_local_revision(kind),
        files=_local_marker_files(kind),
    )[0]


def _remote_ready(model_id: str, path: Path) -> bool:
    spec = remote_model_spec(model_id)
    return check_ready_marker(
        model_id=model_id,
        model_path=path,
        revision=spec["revision"],
        files=spec["required_files"],
    )[0]


def _load_whisper(path: Path) -> bool:
    import mlx.core as mx
    from mlx_whisper.load_models import load_model

    dtype = mx.float16 if running_on_apple_silicon() else mx.float32
    model = load_model(str(path), dtype=dtype)
    del model
    gc.collect()
    try:
        mx.clear_cache()
    except AttributeError:
        pass
    return True


def _load_qwen3(path: Path, strict: bool = False) -> bool:
    from mlx_audio.stt.utils import load_model

    patch_transformers_mistral_kwarg()
    model = load_model(str(path), strict=True) if strict else load_model(str(path))
    del model
    gc.collect()
    return True


def _loader_for(model_type: str):
    return _load_qwen3 if model_type == "qwen3" else _load_whisper


def _prepare_remote_model(model_id: str) -> dict:
    spec = remote_model_spec(model_id)
    path = find_ready_remote_path(model_id)
    if path is None:
        from huggingface_hub import snapshot_download

        sys.stderr.write(
            f"[TypelessMLX] Downloading pinned model {spec['repo_id']}@{spec['revision']}\n"
        )
        sys.stderr.flush()
        downloaded = snapshot_download(
            repo_id=spec["repo_id"],
            revision=spec["revision"],
            allow_patterns=list(spec["required_files"].keys()),
        )
        path = Path(downloaded).expanduser().resolve()
    if path.name != spec["revision"]:
        raise ModelValidationError(
            f"Hugging Face returned revision {path.name}; expected {spec['revision']}"
        )
    try:
        _validate_remote_path(model_id, path, spec)
    except ModelValidationError as exc:
        integrity_failure = str(exc).startswith(
            ("Required file is missing:", "Required path is not a file:", "Wrong size for", "Trusted ")
        )
        if not integrity_failure:
            raise
        from huggingface_hub import snapshot_download

        sys.stderr.write(f"[TypelessMLX] Repairing invalid pinned snapshot: {exc}\n")
        sys.stderr.flush()
        repaired = snapshot_download(
            repo_id=spec["repo_id"],
            revision=spec["revision"],
            allow_patterns=list(spec["required_files"].keys()),
            force_download=True,
        )
        path = Path(repaired).expanduser().resolve()
        _validate_remote_path(model_id, path, spec)
    return {
        "status": "ready",
        "model_id": model_id,
        "path": str(path),
        "source": "remote",
        "revision": spec["revision"],
        "size": model_cache_size(path),
    }


def _validate_remote_path(model_id: str, path: Path, spec: dict) -> None:
    validate_and_mark(
        model_id=model_id,
        model_path=path,
        revision=spec["revision"],
        files=spec["required_files"],
        loader=_loader_for(spec["model_type"]),
        loader_name=(
            "mlx_audio.stt.utils.load_model"
            if spec["model_type"] == "qwen3"
            else "mlx_whisper.load_models.load_model"
        ),
        provenance={
            "type": "huggingface-remote",
            "repo_id": spec["repo_id"],
            "revision": spec["revision"],
        },
    )


def _prepare_local_tea_q5() -> dict:
    """Build the pinned full TEA Q5 artifact from verified BF16 weights."""
    spec = _TEA_Q5_SPEC
    target = _tea_q5_path().resolve()
    revision = spec["revision"]
    if _tea_q5_ready(target):
        return {
            "status": "ready",
            "model_id": _TEA_Q5_MODEL_ID,
            "path": str(target),
            "source": "local-q5",
            "revision": revision,
            "size": model_cache_size(target),
        }

    source_spec = _tea_q5_source_spec()
    prepared_source = _prepare_remote_model(_TEA_Q5_SPEC["source_model_id"])
    source_path = Path(prepared_source["path"]).expanduser().resolve()
    if source_path.name != source_spec["revision"]:
        raise ModelValidationError(
            f"Hugging Face returned TEA revision {source_path.name}; expected {source_spec['revision']}"
        )
    verify_files(source_path, source_spec["required_files"])

    target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    staging = Path(tempfile.mkdtemp(prefix=f".{target.name}.stage-", dir=target.parent))
    try:
        quantization = spec["quantization"]
        from mlx_audio.convert import convert

        patch_transformers_mistral_kwarg()
        convert(
            hf_path=str(source_path),
            mlx_path=str(staging),
            quantize=True,
            q_group_size=int(quantization["group_size"]),
            q_bits=int(quantization["bits"]),
            q_mode=str(quantization["mode"]),
            dtype=str(quantization["dtype"]),
            model_domain="stt",
        )
        try:
            verify_files(staging, spec["required_files"])
        except ModelValidationError as exc:
            raise ModelValidationError(
                "TEA Q5 conversion output differs from the pinned verified artifact; "
                "check the mlx-audio version before retrying"
            ) from exc
        _validate_tea_q5_config(staging)
        _load_qwen3(staging, strict=True)

        publish_staged_artifact(staging, target)
        validate_and_mark(
            model_id=_TEA_Q5_MODEL_ID,
            model_path=target,
            revision=revision,
            files=spec["required_files"],
            loader=lambda path: _load_qwen3(path, strict=True),
            loader_name="mlx_audio.stt.utils.load_model(strict=True)",
            provenance={
                "type": "local-quantization",
                "source": {
                    "repo_id": source_spec["repo_id"],
                    "revision": source_spec["revision"],
                },
                "quantization": quantization,
            },
        )
    except Exception:
        if staging.exists():
            shutil.rmtree(staging, ignore_errors=True)
        raise

    return {
        "status": "ready",
        "model_id": _TEA_Q5_MODEL_ID,
        "path": str(target),
        "source": "local-q5",
        "revision": revision,
        "size": model_cache_size(target),
    }


def _prepare_local_breeze_fp16(path: Path) -> dict:
    kind = "breeze-fp16"
    revision = _breeze_local_revision(kind)
    if _local_breeze_ready(str(path), kind):
        return {
            "status": "ready",
            "model_id": "breeze-asr-25",
            "path": str(path),
            "source": "local-fp16",
            "revision": revision,
        }
    files, provenance = read_conversion_provenance(path, _BREEZE_SOURCE)
    validate_and_mark(
        model_id="breeze-asr-25",
        model_path=path,
        revision=revision,
        files=files,
        loader=_load_whisper,
        loader_name="mlx_whisper.load_models.load_model",
        provenance=provenance,
    )
    return {
        "status": "ready",
        "model_id": "breeze-asr-25",
        "path": str(path),
        "source": "local-fp16",
        "revision": revision,
        "size": model_cache_size(path),
    }


def _prepare_local_breeze_8bit(path: Path) -> dict:
    kind = "breeze-8bit"
    revision = _breeze_local_revision(kind)
    source_required_files = _BREEZE_REMOTE_SPEC["required_files"]
    config_spec = source_required_files["config.json"]
    weights_spec = source_required_files["weights.safetensors"]
    if not config_spec.get("content_sha256"):
        raise ModelValidationError("Pinned Breeze source config has no content SHA-256")
    source_provenance = {
        "type": "huggingface-remote",
        "source": {
            "repo_id": _BREEZE_REMOTE_SPEC["repo_id"],
            "revision": _BREEZE_REMOTE_SPEC["revision"],
        },
        "outputs": {
            "config.json": {
                "size": config_spec["size"],
                "sha256": config_spec["content_sha256"],
            },
            "weights.safetensors": {
                "size": weights_spec["size"],
                "sha256": weights_spec["digest"],
            },
        },
    }
    files, provenance = read_quantization_provenance(path, source_provenance)
    validate_and_mark(
        model_id="breeze-asr-25",
        model_path=path,
        revision=revision,
        files=files,
        loader=_load_whisper,
        loader_name="mlx_whisper.load_models.load_model",
        provenance=provenance,
    )
    return {
        "status": "ready",
        "model_id": "breeze-asr-25",
        "path": str(path),
        "source": "local-8bit",
        "revision": revision,
        "size": model_cache_size(path),
    }


def prepare_model(model_id: str) -> dict:
    """Download, verify, and load a selected model before recording starts."""
    if model_id == "macos-speech":
        return {"status": "ready", "model_id": model_id, "path": "", "source": "native"}
    if model_id == _TEA_Q5_MODEL_ID:
        return _prepare_local_tea_q5()
    if model_id == "breeze-asr-25":
        local_candidates = (
            (Path(BREEZE_8BIT_MODEL).expanduser(), _prepare_local_breeze_8bit),
            (Path(BREEZE_FP16_MODEL).expanduser(), _prepare_local_breeze_fp16),
        )
        errors: list[str] = []
        for path, prepare_local in local_candidates:
            if not path.is_dir():
                continue
            try:
                if _local_breeze_ready(
                    str(path), "breeze-8bit" if "8bit" in path.name else "breeze-fp16"
                ):
                    return {
                        "status": "ready",
                        "model_id": model_id,
                        "path": str(path),
                        "source": "local-8bit" if "8bit" in path.name else "local-fp16",
                        "revision": _breeze_local_revision(
                            "breeze-8bit" if "8bit" in path.name else "breeze-fp16"
                        ),
                        "size": model_cache_size(path),
                    }
                return_value = prepare_local(path)
                return return_value
            except Exception as exc:
                message = f"{path.name}: {type(exc).__name__}: {exc}"
                errors.append(message)
                sys.stderr.write(f"[TypelessMLX] {message}; trying next Breeze source\n")
                sys.stderr.flush()
        try:
            return _prepare_remote_model(model_id)
        except Exception as exc:
            details = "; ".join(errors)
            if details:
                raise RuntimeError(f"Remote fallback failed ({exc}); local checks: {details}") from exc
            raise
    return _prepare_remote_model(model_id)


def _candidate_paths(model_id: str) -> list[tuple[Path, str, dict[str, dict]]]:
    if model_id == "breeze-asr-25":
        candidates = [
            (
                Path(BREEZE_8BIT_MODEL).expanduser(),
                _breeze_local_revision("breeze-8bit"),
                _local_marker_files("breeze-8bit"),
            ),
            (
                Path(BREEZE_FP16_MODEL).expanduser(),
                _breeze_local_revision("breeze-fp16"),
                _local_marker_files("breeze-fp16"),
            ),
        ]
        spec = remote_model_spec(model_id)
        candidates.append(
            (
                cache_snapshot_path(spec["repo_id"], spec["revision"]),
                spec["revision"],
                spec["required_files"],
            )
        )
        return candidates
    if model_id == _TEA_Q5_MODEL_ID:
        return [
            (
                _tea_q5_path(),
                _TEA_Q5_SPEC["revision"],
                _TEA_Q5_SPEC["required_files"],
            )
        ]
    spec = remote_model_spec(model_id)
    return [
        (
            cache_snapshot_path(spec["repo_id"], spec["revision"]),
            spec["revision"],
            spec["required_files"],
        )
    ]


def check_model_status(model_id: str) -> dict:
    if model_id == "macos-speech":
        return {"status": "ready", "model_id": model_id, "path": "", "size": 0}
    existing: list[tuple[Path, str, dict[str, dict]]] = []
    for path, revision, files in _candidate_paths(model_id):
        if not path.is_dir():
            continue
        existing.append((path, revision, files))
        ready, _reason = check_ready_marker(
            model_id=model_id,
            model_path=path,
            revision=revision,
            files=files,
        )
        if ready:
            return {
                "status": "ready",
                "model_id": model_id,
                "path": str(path),
                "size": model_cache_size(path),
            }
    if existing:
        path = existing[0][0]
        return {
            "status": "needs_repair",
            "model_id": model_id,
            "path": str(path),
            "size": model_cache_size(path),
            "message": "Model files need integrity and loader validation",
        }
    return {"status": "not_installed", "model_id": model_id, "path": "", "size": 0}


_qwen3_model = None
_qwen3_model_path = None


def _same_directory(left: Path, right: Path) -> bool:
    """Compare two model directories, tolerating a symlinked cache."""
    if left == right:
        return True
    try:
        return left.resolve() == right.resolve()
    except OSError:
        return False


def _qwen3_transcribe_options(model_path: str) -> dict:
    """Return the manifest's own generation options for this model directory.

    TEA-ASR degrades with the Whisper-style system prompt: it then splits
    English words, returning "m l x" instead of "mlx".  Its model card asks
    for language="Chinese", so the options live beside each pinned entry.
    """
    expanded = Path(model_path).expanduser()
    for model_id, spec in _MODEL_MANIFEST.get("local_models", {}).items():
        if spec.get("model_type") != "qwen3" or not spec.get("transcribe_options"):
            continue
        local_path = Path(spec["path"]).expanduser()
        if model_path == model_id or _same_directory(expanded, local_path):
            return dict(spec["transcribe_options"])
    for spec in _MODEL_MANIFEST["models"].values():
        if spec.get("model_type") != "qwen3" or not spec.get("transcribe_options"):
            continue
        cached = cache_snapshot_path(spec["repo_id"], spec["revision"])
        if model_path == spec["repo_id"] or _same_directory(expanded, cached):
            return dict(spec["transcribe_options"])
    return {}


def transcribe_qwen3(audio_path: str, model_path: str, language: str | None,
                     remove_fillers: bool = False) -> str:
    global _qwen3_model, _qwen3_model_path
    from mlx_audio.stt.utils import load_model
    from mlx_audio.stt.generate import generate_transcription
    if _qwen3_model is None or _qwen3_model_path != model_path:
        sys.stderr.write(f"[TypelessMLX] Loading Qwen3-ASR model: {os.path.basename(model_path)}\n")
        sys.stderr.flush()
        patch_transformers_mistral_kwarg()
        _qwen3_model = load_model(model_path, strict=True) if _same_directory(
            Path(model_path).expanduser(), _tea_q5_path()
        ) else load_model(model_path)
        _qwen3_model_path = model_path
    import tempfile
    tmp_path = os.path.join(tempfile.gettempdir(), f"typelessmlx_qwen3_{os.getpid()}")
    options = _qwen3_transcribe_options(model_path)
    if not options:
        # Models without their own options keep the original Whisper-style prompt.
        options = {
            "system_prompt": "請以繁體中文忠實輸出語音辨識原文，保留語氣詞，不改寫或補上標點。"
        }
    result = generate_transcription(
        model=_qwen3_model,
        audio=audio_path,
        output_path=tmp_path,
        format="txt",
        **options,
    )
    try:
        os.remove(tmp_path + ".txt")
    except OSError:
        pass
    text = (result.text if hasattr(result, "text") else str(result)).strip()
    return strip_private_use(text)


def transcribe(audio_path: str, model_path: str, language: str | None,
               initial_prompt: str | None = None, model_type: str = "whisper",
               remove_fillers: bool = False) -> str:
    model_path = require_ready_model_path(model_path, model_type)
    if model_type == "qwen3":
        return transcribe_qwen3(audio_path, model_path, language, remove_fillers)
    import mlx_whisper
    use_fp16 = model_type == "whisper" and running_on_apple_silicon()
    if use_fp16:
        sys.stderr.write(
            "[TypelessMLX] Apple Silicon detected, using fp16 compute for non-quantized operations\n"
        )
        sys.stderr.flush()
    result = mlx_whisper.transcribe(
        audio_path,
        path_or_hf_repo=model_path,
        language=language or None,
        initial_prompt=initial_prompt or _TRANSCRIPTION_PROMPT,
        verbose=False,
        fp16=use_fp16,
    )
    text = result.get("text", "").strip()
    return text


def _breeze_ready_path() -> str | None:
    for path, kind in (
        (BREEZE_8BIT_MODEL, "breeze-8bit"),
        (BREEZE_FP16_MODEL, "breeze-fp16"),
    ):
        if _local_breeze_ready(path, kind):
            return path
    remote_path = find_ready_remote_path("breeze-asr-25")
    if remote_path is not None and _remote_ready("breeze-asr-25", remote_path):
        return str(remote_path)
    return None


def resolve_model(requested: str | None) -> str:
    """Resolve only a model that has a current successful readiness marker."""
    requested = requested.strip() if requested else ""
    if requested in {"", "breeze-asr-25", BREEZE_8BIT_MODEL, BREEZE_FP16_MODEL, BREEZE_REMOTE_MODEL}:
        ready_path = _breeze_ready_path()
        if ready_path is not None:
            sys.stderr.write(f"[TypelessMLX] Using ready Breeze artifact: {ready_path}\n")
            sys.stderr.flush()
            return ready_path
        return requested or FALLBACK_MODEL

    for model_id, spec in _MODEL_MANIFEST.get("local_models", {}).items():
        local_path = Path(spec["path"]).expanduser()
        requested_path = Path(requested).expanduser()
        if requested == model_id or _same_directory(requested_path, local_path):
            if local_path.is_dir() and _tea_q5_ready(local_path):
                return str(local_path.resolve())
            return requested

    for model_id, spec in _MODEL_MANIFEST["models"].items():
        cached = cache_snapshot_path(spec["repo_id"], spec["revision"])
        if requested == spec["repo_id"] or Path(requested).expanduser().resolve() == cached.resolve():
            if cached.is_dir() and _remote_ready(model_id, cached):
                return str(cached)
            return requested
    return requested


def require_ready_model_path(requested: str, model_type: str) -> str:
    """Refuse inference unless the requested path has a valid readiness marker."""
    path = resolve_model(requested)
    expanded = Path(path).expanduser()
    if model_type == "qwen3":
        for model_id, spec in _MODEL_MANIFEST.get("local_models", {}).items():
            cached = Path(spec["path"]).expanduser()
            requested_matches = requested == model_id or _same_directory(expanded, cached)
            if requested_matches and cached.is_dir() and _tea_q5_ready(cached):
                return str(cached.resolve())
        # Any pinned Qwen3-ASR-family entry may be selected, including TEA-ASR.
        for model_id, spec in _MODEL_MANIFEST["models"].items():
            if spec.get("model_type") != "qwen3":
                continue
            cached = cache_snapshot_path(spec["repo_id"], spec["revision"])
            candidate = cached if path == spec["repo_id"] else expanded
            if candidate.is_dir() and _remote_ready(model_id, candidate):
                return str(candidate)
        raise ModelValidationError("Qwen3-ASR is not ready; prepare the model before transcription")

    local_candidates = (
        (Path(BREEZE_8BIT_MODEL).expanduser(), "breeze-8bit"),
        (Path(BREEZE_FP16_MODEL).expanduser(), "breeze-fp16"),
    )
    for candidate, kind in local_candidates:
        if expanded.resolve() == candidate.resolve() and _local_breeze_ready(str(candidate), kind):
            return str(candidate)

    for model_id, spec in _MODEL_MANIFEST["models"].items():
        cached = cache_snapshot_path(spec["repo_id"], spec["revision"])
        requested_matches = path == spec["repo_id"] or expanded.resolve() == cached.resolve()
        if requested_matches and cached.is_dir() and _remote_ready(model_id, cached):
            return str(cached)
    raise ModelValidationError("Selected model is not ready; prepare it before transcription")


def _run_readiness_command(args: argparse.Namespace) -> int:
    try:
        if args.check_model:
            send(check_model_status(args.check_model))
            return 0
        result = prepare_model(args.prepare_model)
        send(result)
        return 0
    except Exception as exc:
        send(
            {
                "status": "error",
                "model_id": args.prepare_model or args.check_model,
                "message": f"{type(exc).__name__}: {exc}",
            }
        )
        return 1


def main(argv: list[str] | None = None):
    parser = argparse.ArgumentParser(add_help=False)
    command = parser.add_mutually_exclusive_group()
    command.add_argument("--check-model")
    command.add_argument("--prepare-model")
    args, _unknown = parser.parse_known_args(argv)
    if args.check_model or args.prepare_model:
        return _run_readiness_command(args)

    # Signal Swift that we're ready
    send({"status": "ready"})
    sys.stderr.write("[TypelessMLX] Python backend ready\n")
    sys.stderr.write(f"[TypelessMLX] Whisper compute dtype: {'fp16' if running_on_apple_silicon() else 'fp32'} (quantized weight metadata is model-specific, arch: {platform.machine()})\n")
    sys.stderr.flush()

    for raw_line in sys.stdin:
        line = raw_line.strip()
        if not line:
            continue

        try:
            req = json.loads(line)
        except json.JSONDecodeError as e:
            sys.stderr.write(f"[TypelessMLX] JSON parse error: {e}\n")
            sys.stderr.flush()
            continue

        req_id = req.get("id", "")
        action = req.get("action", "")

        try:
            if action == "ping":
                send({"id": req_id, "status": "pong"})

            elif action == "transcribe":
                audio_path = req.get("audio_path", "")
                if not audio_path or not os.path.exists(audio_path):
                    send({"id": req_id, "text": "", "error": f"Audio file not found: {audio_path}"})
                    continue

                model = resolve_model(req.get("model"))
                language = req.get("language")
                initial_prompt = req.get("initial_prompt")
                model_type = req.get("model_type", "whisper")
                remove_fillers = req.get("remove_fillers", False)

                sys.stderr.write(f"[TypelessMLX] Transcribing with model: {os.path.basename(model)}, type: {model_type}, lang: {language or 'auto'}, remove_fillers: {remove_fillers}\n")
                sys.stderr.flush()

                text = transcribe(audio_path, model, language, initial_prompt, model_type, remove_fillers)
                send({"id": req_id, "text": text, "error": None})

            else:
                send({"id": req_id, "error": f"Unknown action: {action}"})

        except Exception as e:
            error_msg = f"{type(e).__name__}: {e}"
            sys.stderr.write(f"[TypelessMLX] Error handling '{action}': {traceback.format_exc()}\n")
            sys.stderr.flush()
            send({"id": req_id, "text": "", "error": error_msg})


if __name__ == "__main__":
    sys.exit(main())
