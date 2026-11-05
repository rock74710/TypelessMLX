"""TEA-ASR-1.1 support: output cleanup, model routing, and tokenizer compatibility."""

import json
import sys
import types
import unittest
from pathlib import Path
from unittest.mock import patch

import model_validation
import transcribe_server


def _fake_mlx_audio(text: str, seen: dict | None = None) -> dict:
    generated = types.SimpleNamespace(text=text)
    utils_module = types.ModuleType("mlx_audio.stt.utils")
    utils_module.load_model = lambda _path: object()
    generate_module = types.ModuleType("mlx_audio.stt.generate")

    def generate_transcription(**kwargs):
        if seen is not None:
            seen.update(kwargs)
        return generated

    generate_module.generate_transcription = generate_transcription
    package = types.ModuleType("mlx_audio")
    package.__path__ = []
    stt_package = types.ModuleType("mlx_audio.stt")
    stt_package.__path__ = []
    return {
        "mlx_audio": package,
        "mlx_audio.stt": stt_package,
        "mlx_audio.stt.utils": utils_module,
        "mlx_audio.stt.generate": generate_module,
    }


class PrivateUseStrippingTests(unittest.TestCase):
    """TEA-ASR marks 1,161 Traditional tokens with a trailing private-use char."""

    def test_private_use_marks_are_removed_from_output(self):
        marked = "我昨天用 MLX 跑語音辨識，速度很快"
        with patch.dict(sys.modules, _fake_mlx_audio(marked)):
            transcribe_server._qwen3_model = None
            transcribe_server._qwen3_model_path = None
            result = transcribe_server.transcribe_qwen3(
                "/fixture.wav", "/verified/tea", "zh"
            )
        self.assertEqual(result, "我昨天用 MLX 跑語音辨識，速度很快")

    def test_ordinary_text_is_unchanged(self):
        with patch.dict(sys.modules, _fake_mlx_audio("嗯 原始辨識結果")):
            transcribe_server._qwen3_model = None
            transcribe_server._qwen3_model_path = None
            result = transcribe_server.transcribe_qwen3(
                "/fixture.wav", "/verified/tea", "zh"
            )
        self.assertEqual(result, "嗯 原始辨識結果")


class TranscribeOptionTests(unittest.TestCase):
    """The Whisper-style system prompt makes TEA split English words.

    Observed on this machine: with that prompt TEA mini returned "m l x",
    without it "mlx".  The model card asks for language="Chinese" instead,
    so each manifest entry carries its own options.
    """

    def _run(self, model_id: str) -> dict:
        spec = model_validation.remote_model_spec(model_id)
        cached = model_validation.cache_snapshot_path(spec["repo_id"], spec["revision"])
        seen: dict = {}
        with patch.dict(sys.modules, _fake_mlx_audio("文字", seen)):
            transcribe_server._qwen3_model = None
            transcribe_server._qwen3_model_path = None
            transcribe_server.transcribe_qwen3(
                "/fixture.wav", str(cached), "zh"
            )
        return seen

    def test_tea_models_get_language_and_no_system_prompt(self):
        for model_id in ("tea-asr-11", "tea-asr-11-mini"):
            seen = self._run(model_id)
            self.assertEqual(seen.get("language"), "Chinese", model_id)
            self.assertNotIn("system_prompt", seen, model_id)

    def test_existing_qwen3_model_keeps_its_system_prompt(self):
        seen = self._run("qwen3-asr-0.6b")
        self.assertIn("保留語氣詞", seen.get("system_prompt", ""))
        self.assertNotIn("language", seen)


class ManifestTests(unittest.TestCase):
    def test_both_tea_models_are_pinned_qwen3_entries(self):
        manifest = model_validation.load_model_manifest()
        for model_id, repo in (
            ("tea-asr-11", "JacobLinCool/TEA-ASR-1.1"),
            ("tea-asr-11-mini", "JacobLinCool/TEA-ASR-1.1-mini"),
        ):
            spec = manifest["models"][model_id]
            self.assertEqual(spec["model_type"], "qwen3")
            self.assertEqual(spec["repo_id"], repo)
            self.assertRegex(spec["revision"], r"^[0-9a-f]{40}$")
            required = spec["required_files"]
            # mlx_audio needs these to build the feature extractor and tokenizer.
            for name in (
                "config.json",
                "model.safetensors",
                "preprocessor_config.json",
                "tokenizer.json",
                "tokenizer_config.json",
            ):
                self.assertIn(name, required, f"{model_id} missing {name}")
            self.assertEqual(
                required["model.safetensors"]["algorithm"], "sha256"
            )


class Qwen3RoutingTests(unittest.TestCase):
    """Readiness must resolve by the requested model, not one hardcoded id."""

    def test_ready_tea_mini_path_is_accepted(self):
        spec = model_validation.remote_model_spec("tea-asr-11-mini")
        cached = model_validation.cache_snapshot_path(spec["repo_id"], spec["revision"])
        with patch.object(transcribe_server, "resolve_model", return_value=str(cached)), \
             patch.object(Path, "is_dir", return_value=True), \
             patch.object(
                 transcribe_server,
                 "_remote_ready",
                 side_effect=lambda model_id, path: model_id == "tea-asr-11-mini",
             ):
            resolved = transcribe_server.require_ready_model_path(str(cached), "qwen3")
        self.assertEqual(Path(resolved), cached)

    def test_unready_qwen3_model_is_refused(self):
        spec = model_validation.remote_model_spec("tea-asr-11")
        cached = model_validation.cache_snapshot_path(spec["repo_id"], spec["revision"])
        with patch.object(transcribe_server, "resolve_model", return_value=str(cached)), \
             patch.object(Path, "is_dir", return_value=True), \
             patch.object(transcribe_server, "_remote_ready", return_value=False):
            with self.assertRaises(model_validation.ModelValidationError):
                transcribe_server.require_ready_model_path(str(cached), "qwen3")


class TokenizerCompatibilityTests(unittest.TestCase):
    """TEA's tokenizer_config.json ships fix_mistral_regex.

    transformers 5.3.0 then passes that key both explicitly and through
    **kwargs, so loading raises TypeError before any audio is read.
    """

    @staticmethod
    def _fake_backend():
        class TokenizersBackend:
            def __init__(self, *args, **kwargs):
                self.seen = dict(kwargs)
                # Reproduces the transformers 5.3.0 duplicate-keyword call.
                self._patch_mistral_regex(
                    "tok",
                    None,
                    fix_mistral_regex=kwargs.get("fix_mistral_regex"),
                    **kwargs,
                )

            @staticmethod
            def _patch_mistral_regex(tokenizer, name, *, fix_mistral_regex=None,
                                     **kwargs):
                return tokenizer

        return TokenizersBackend

    def test_duplicate_keyword_is_dropped_so_construction_succeeds(self):
        backend = self._fake_backend()
        with self.assertRaises(TypeError):
            backend(fix_mistral_regex=True, errors="replace")
        self.assertTrue(transcribe_server.patch_transformers_mistral_kwarg(backend))
        instance = backend(fix_mistral_regex=True, errors="replace")
        self.assertNotIn("fix_mistral_regex", instance.seen)
        self.assertEqual(instance.seen["errors"], "replace")

    def test_patch_is_applied_once_and_leaves_other_kwargs_alone(self):
        backend = self._fake_backend()
        self.assertTrue(transcribe_server.patch_transformers_mistral_kwarg(backend))
        first = backend.__init__
        self.assertFalse(transcribe_server.patch_transformers_mistral_kwarg(backend))
        self.assertIs(backend.__init__, first)
        instance = backend(errors="replace")
        self.assertEqual(instance.seen, {"errors": "replace"})

    def test_default_lookup_reports_whether_it_installed_the_wrapper(self):
        """Without transformers importable the helper must stay silent."""
        with patch.dict(sys.modules, {"transformers": None}):
            self.assertFalse(transcribe_server.patch_transformers_mistral_kwarg())


if __name__ == "__main__":
    unittest.main()
