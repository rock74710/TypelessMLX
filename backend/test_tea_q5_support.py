"""Full TEA-ASR Q5 model routing and readiness support."""

from contextlib import ExitStack, contextmanager
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import types
import unittest
from unittest.mock import patch

import model_validation
import transcribe_server


def _file_spec(data: bytes) -> dict:
    return {
        "size": len(data),
        "algorithm": "sha256",
        "digest": hashlib.sha256(data).hexdigest(),
    }


def _test_config() -> bytes:
    return json.dumps({
        "model_type": "qwen3_asr",
        "dtype": "bfloat16",
        "quantization": {"bits": 5, "group_size": 64, "mode": "affine"},
        "quantization_config": {"bits": 5, "group_size": 64, "mode": "affine"},
    }).encode("utf-8")


class TeaQ5TestCase(unittest.TestCase):
    @contextmanager
    def q5_environment(self, root: Path, converted_weights: bytes = b"fixed q5 weights"):
        source_revision = "test-pinned-source"
        source = root / source_revision
        source.mkdir(parents=True)
        source_config = b"verified bf16 source config"
        source_weights = b"verified bf16 source weights"
        (source / "config.json").write_bytes(source_config)
        (source / "model.safetensors").write_bytes(source_weights)

        output_config = _test_config()
        output_files = {
            "config.json": _file_spec(output_config),
            "model.safetensors": _file_spec(b"fixed q5 weights"),
        }
        target = root / "models" / "tea-asr-11-mlx-q5"
        spec = {
            "model_type": "qwen3",
            "path": str(target),
            "source_model_id": "tea-asr-11",
            "source_repo_id": "JacobLinCool/TEA-ASR-1.1",
            "source_revision": source_revision,
            "revision": f"local:tea-asr-11-q5:{source_revision}:q5-g64-affine",
            "quantization": {
                "bits": 5,
                "group_size": 64,
                "mode": "affine",
                "dtype": "bfloat16",
            },
            "transcribe_options": {"language": "Chinese"},
            "required_files": output_files,
        }
        source_spec = {
            "repo_id": spec["source_repo_id"],
            "revision": source_revision,
            "required_files": {
                "config.json": _file_spec(source_config),
                "model.safetensors": _file_spec(source_weights),
            },
        }
        manifest = dict(transcribe_server._MODEL_MANIFEST)
        manifest["local_models"] = {"tea-asr-11-q5": spec}
        converter = unittest.mock.Mock()

        def convert(**kwargs):
            converter(**kwargs)
            output = Path(kwargs["mlx_path"])
            (output / "config.json").write_bytes(output_config)
            (output / "model.safetensors").write_bytes(converted_weights)

        mlx_audio = types.ModuleType("mlx_audio")
        mlx_audio.__path__ = []
        convert_module = types.ModuleType("mlx_audio.convert")
        convert_module.convert = convert
        modules = {
            "mlx_audio": mlx_audio,
            "mlx_audio.convert": convert_module,
        }

        with ExitStack() as stack:
            stack.enter_context(patch.object(transcribe_server, "_TEA_Q5_SPEC", spec))
            stack.enter_context(patch.object(transcribe_server, "_MODEL_MANIFEST", manifest))
            stack.enter_context(patch.object(
                transcribe_server, "_tea_q5_source_spec", return_value=source_spec
            ))
            loader = stack.enter_context(patch.object(
                transcribe_server, "_load_qwen3", return_value=True
            ))
            stack.enter_context(patch.object(
                transcribe_server, "_prepare_remote_model", return_value={"path": str(source)}
            ))
            stack.enter_context(patch.dict(sys.modules, modules))
            yield target, source, spec, converter, loader


class TeaQ5ManifestTests(unittest.TestCase):
    def test_full_q5_has_a_pinned_local_artifact_spec(self):
        manifest = model_validation.load_model_manifest()
        spec = manifest["local_models"]["tea-asr-11-q5"]

        self.assertEqual(spec["model_type"], "qwen3")
        self.assertEqual(spec["source_model_id"], "tea-asr-11")
        self.assertEqual(spec["source_repo_id"], "JacobLinCool/TEA-ASR-1.1")
        self.assertEqual(spec["source_revision"], manifest["models"]["tea-asr-11"]["revision"])
        self.assertEqual(spec["quantization"], {
            "bits": 5,
            "group_size": 64,
            "mode": "affine",
            "dtype": "bfloat16",
        })
        self.assertEqual(spec["transcribe_options"], {"language": "Chinese"})
        for name in (
            "config.json",
            "model.safetensors",
            "added_tokens.json",
            "tokenizer_config.json",
            "special_tokens_map.json",
            "tokenizer.json",
            "generation_config.json",
            "preprocessor_config.json",
        ):
            self.assertIn(name, spec["required_files"])
            self.assertEqual(spec["required_files"][name]["algorithm"], "sha256")
        self.assertNotIn("minimal_injection_deployability.json", spec["required_files"])
        self.assertNotIn("model.safetensors.index.json", spec["required_files"])


class TeaQ5PreparationTests(TeaQ5TestCase):
    def test_prepare_verifies_source_then_publishes_and_marks_final_path(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            with self.q5_environment(Path(temp_dir)) as (target, source, spec, converter, loader):
                self.assertEqual(
                    transcribe_server.check_model_status("tea-asr-11-q5")["status"],
                    "not_installed",
                )
                result = transcribe_server.prepare_model("tea-asr-11-q5")

                self.assertEqual(result["status"], "ready")
                self.assertEqual(result["path"], str(target.resolve()))
                self.assertEqual(
                    transcribe_server.check_model_status("tea-asr-11-q5")["status"],
                    "ready",
                )
                marker = json.loads(
                    (target / model_validation.READY_MARKER_NAME).read_text(encoding="utf-8")
                )
                self.assertEqual(marker["model_path"], str(target.resolve()))
                self.assertEqual(marker["model_id"], "tea-asr-11-q5")
                self.assertEqual((source / "model.safetensors").read_bytes(), b"verified bf16 source weights")
                converter.assert_called_once()
                self.assertEqual(loader.call_count, 2)
                self.assertTrue(all(call.kwargs["strict"] for call in loader.call_args_list))
                self.assertEqual(
                    transcribe_server.require_ready_model_path(str(target), "qwen3"),
                    str(target.resolve()),
                )
                (target / "model.safetensors").write_bytes(b"tampered after readiness")
                self.assertEqual(
                    transcribe_server.check_model_status("tea-asr-11-q5")["status"],
                    "needs_repair",
                )
                with self.assertRaises(model_validation.ModelValidationError):
                    transcribe_server.require_ready_model_path(str(target), "qwen3")

    def test_source_tampering_stops_before_conversion(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            with self.q5_environment(Path(temp_dir)) as (_target, source, _spec, converter, _loader):
                (source / "model.safetensors").write_bytes(b"tampered source")

                with self.assertRaises(model_validation.ModelValidationError):
                    transcribe_server.prepare_model("tea-asr-11-q5")

                converter.assert_not_called()

    def test_unexpected_conversion_hash_is_rejected_before_publish(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            with self.q5_environment(
                Path(temp_dir), converted_weights=b"unexpected q5 weights"
            ) as (target, _source, _spec, converter, loader):
                with self.assertRaisesRegex(
                    model_validation.ModelValidationError, "differs from the pinned verified artifact"
                ):
                    transcribe_server.prepare_model("tea-asr-11-q5")

                converter.assert_called_once()
                loader.assert_not_called()
                self.assertFalse(target.exists())

    def test_unready_and_unknown_models_are_rejected(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            with self.q5_environment(Path(temp_dir)) as (target, _source, _spec, _converter, _loader):
                target.mkdir(parents=True)
                with self.assertRaises(model_validation.ModelValidationError):
                    transcribe_server.require_ready_model_path(str(target), "qwen3")
            with self.assertRaises(model_validation.ModelValidationError):
                transcribe_server.prepare_model("unknown-model")
            with self.assertRaises(model_validation.ModelValidationError):
                transcribe_server.check_model_status("unknown-model")


class TeaQ5RoutingTests(TeaQ5TestCase):
    def test_local_q5_path_gets_chinese_options_and_strict_runtime_load(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            with self.q5_environment(Path(temp_dir)) as (target, _source, spec, _converter, _loader):
                self.assertEqual(
                    transcribe_server._qwen3_transcribe_options(str(target)),
                    {"language": "Chinese"},
                )

                seen = {}
                utils_module = types.ModuleType("mlx_audio.stt.utils")
                utils_module.load_model = lambda path, **kwargs: seen.update(
                    {"path": path, "loader_options": kwargs}
                ) or object()
                generate_module = types.ModuleType("mlx_audio.stt.generate")

                def generate_transcription(**kwargs):
                    seen["generation"] = kwargs
                    return types.SimpleNamespace(text="辨識結果")

                generate_module.generate_transcription = generate_transcription
                package = types.ModuleType("mlx_audio")
                package.__path__ = []
                stt_package = types.ModuleType("mlx_audio.stt")
                stt_package.__path__ = []
                modules = {
                    "mlx_audio": package,
                    "mlx_audio.stt": stt_package,
                    "mlx_audio.stt.utils": utils_module,
                    "mlx_audio.stt.generate": generate_module,
                }
                previous_model = transcribe_server._qwen3_model
                previous_path = transcribe_server._qwen3_model_path
                try:
                    transcribe_server._qwen3_model = None
                    transcribe_server._qwen3_model_path = None
                    with patch.dict(sys.modules, modules):
                        text = transcribe_server.transcribe_qwen3(
                            "/fixture.wav", str(target), "zh"
                        )
                finally:
                    transcribe_server._qwen3_model = previous_model
                    transcribe_server._qwen3_model_path = previous_path

                self.assertEqual(text, "辨識結果")
                self.assertEqual(seen["loader_options"], {"strict": True})
                self.assertEqual(seen["generation"]["language"], "Chinese")
                self.assertNotIn("system_prompt", seen["generation"])


if __name__ == "__main__":
    unittest.main()
