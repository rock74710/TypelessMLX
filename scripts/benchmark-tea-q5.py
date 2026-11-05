#!/usr/bin/env python3
"""Compare local TEA BF16/Q5 weights without changing application settings."""
import argparse
import hashlib
import importlib.metadata
import json
from pathlib import Path
import platform
import statistics
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from model_validation import cache_snapshot_path, remote_model_spec, verify_files
from transcribe_server import patch_transformers_mistral_kwarg, strip_private_use


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("convert", "benchmark"))
    parser.add_argument("model", choices=("tea-asr-11-mini", "tea-asr-11"))
    parser.add_argument("--q5-root", type=Path, required=True)
    parser.add_argument("--variant", choices=("bf16", "q5"), default="bf16")
    parser.add_argument("--audio", type=Path, nargs="+", default=[])
    parser.add_argument("--repeats", type=int, default=5)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists():
        parser.error("Output already exists")
    if args.repeats < 1 or (args.action == "benchmark" and not args.audio):
        parser.error("Benchmark needs audio and positive repeats")
    spec = remote_model_spec(args.model)
    source = cache_snapshot_path(spec["repo_id"], spec["revision"])
    verify_files(source, spec["required_files"])
    destination = args.q5_root / args.model
    patch_transformers_mistral_kwarg()
    if args.action == "convert":
        if destination.exists():
            parser.error("Q5 destination already exists")
        from mlx_audio.convert import convert
        start = time.perf_counter()
        convert(str(source), str(destination), quantize=True, q_group_size=64,
                q_bits=5, q_mode="affine", model_domain="stt")
        record = {"model": args.model, "source_revision": spec["revision"],
                  "source_repo": spec["repo_id"], "bits": 5, "group_size": 64,
                  "mode": "affine", "conversion_seconds": time.perf_counter() - start,
                  "files": {p.name: {"bytes": p.stat().st_size, "sha256": digest(p)}
                            for p in destination.iterdir() if p.is_file()}}
        (destination / "benchmark-provenance.json").write_text(json.dumps(record, indent=2))
    else:
        import mlx.core as mx
        import soundfile as sf
        from mlx_audio.stt.utils import load_model
        path = source if args.variant == "bf16" else destination
        if args.variant == "q5":
            provenance = json.loads((path / "benchmark-provenance.json").read_text())
            if provenance["source_revision"] != spec["revision"]:
                raise ValueError("Q5 source revision differs")
            for name, expected in provenance["files"].items():
                if digest(path / name) != expected["sha256"]:
                    raise ValueError(f"Q5 digest differs: {name}")
        mx.reset_peak_memory()
        start = time.perf_counter()
        model = load_model(str(path), strict=True)
        mx.synchronize()
        load_seconds = time.perf_counter() - start
        samples = []
        for audio in args.audio:
            runs = []
            # The first run is separate from the measured warm repetitions.
            for index in range(args.repeats + 1):
                start = time.perf_counter()
                result = model.generate(str(audio), language="Chinese")
                mx.synchronize()
                raw = result.text.strip()
                runs.append({"seconds": time.perf_counter() - start,
                             "text": strip_private_use(raw), "raw_text": raw})
            info = sf.info(str(audio))
            samples.append({"audio": str(audio), "sha256": digest(audio),
                            "duration_seconds": info.duration, "first_run": runs[0],
                            "warm_runs": runs[1:],
                            "median_seconds": statistics.median(r["seconds"] for r in runs[1:])})
        record = {"model": args.model, "variant": args.variant,
                  "source_revision": spec["revision"], "model_path": str(path),
                  "weight_bytes": sum(p.stat().st_size for p in path.glob("*.safetensors")),
                  "load_seconds": load_seconds, "peak_mlx_gib": mx.get_peak_memory() / 2**30,
                  "platform": platform.platform(), "machine": platform.machine(),
                  "versions": {p: importlib.metadata.version(p)
                               for p in ("mlx", "mlx-audio", "mlx-lm", "transformers")},
                  "samples": samples}
    args.output.write_text(json.dumps(record, ensure_ascii=False, indent=2) + "\n")
    print(f"Saved {args.output}")


if __name__ == "__main__":
    main()
