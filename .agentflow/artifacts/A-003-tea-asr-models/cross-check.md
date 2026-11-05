# Cross-check: TEA-ASR-1.1 as optional models

* _2026-11-05 18:18:41 +0800 (claude-opus-5/high)_

Reviewed commit: c127ef0ca30a01cae2fa3ac19212c08490a7c264

## Outcome: PASS

Outcome: PASS

Checked each named item against the source, not the diff rendering.

**Private-use stripping** — `backend/transcribe_server.py:42` compiles
`re.compile("[-]")` (verified by reading the raw literal with
`repr`, since the diff renders the characters invisibly). The range is exactly
U+E000..U+F8FF. `strip_private_use` is applied at the single correct place,
`transcribe_server.py:521`, on the Qwen3 return path only; the Whisper path is
untouched. Supplementary-plane PUA (U+F0000+, U+100000+) is not covered, but
the Ask and the observed TEA marks are BMP-only, so this is correct scope, not
a gap. `backend/test_tea_asr_support.py:52` exercises both boundary code
points.

**Per-model `transcribe_options` routing** — `_qwen3_transcribe_options`
(`transcribe_server.py:476`) skips non-qwen3 entries and entries without
options, so `qwen3-asr-0.6b` keeps the original system prompt verbatim; the
fallback at `transcribe_server.py:502` reproduces the old prompt string
unchanged. Behaviour for the pre-existing model is bit-identical. The
`**options` splat is safe because the two call-site keys (`system_prompt`,
`language`) are disjoint from the fixed kwargs.

**`_same_directory`** (`transcribe_server.py:463`) — fast-path equality, then
`resolve()` on both sides, with `OSError` swallowed to `False`. `resolve()` is
non-strict in Python 3.6+, so a not-yet-downloaded snapshot path compares
cleanly rather than raising; the tests rely on exactly that. The comparison is
consistent with the pre-existing idiom at `transcribe_server.py:575` in
`resolve_model`, and adds an error guard that line lacks.

**Generalized qwen3 lookup in `require_ready_model_path`**
(`transcribe_server.py:586-595`) — no cross-model leakage is possible: the
candidate directory is accepted only if `_remote_ready(model_id, candidate)`
passes, and `check_ready_marker` compares `marker["model_id"]` and
`marker["revision"]` against the spec, so a TEA snapshot cannot satisfy the
`qwen3-asr-0.6b` entry or vice versa. The loop is cheap (stat-only
fingerprint, no re-hashing). The raised `ModelValidationError` message is
unchanged, so the Swift-side error handling is unaffected.

**`patch_transformers_mistral_kwarg`** (`transcribe_server.py:52`) —
idempotence is sound. `functools.wraps` copies the wrapped function's
`__dict__`, but the flag check at line 70 reads `backend.__init__` *before*
wrapping, so a second call sees the already-flagged wrapper and returns
`False` without re-wrapping. Verified by
`test_patch_is_applied_once_and_leaves_other_kwargs_alone`, which asserts
object identity of `backend.__init__` across the second call. The injectable
`backend` parameter is genuinely injectable (plain class attribute assignment,
no `transformers` import on that branch) and the default branch catches both
`ImportError` and `AttributeError`, returning `False` rather than crashing
startup. The wrapper drops only `fix_mistral_regex` and forwards everything
else, confirmed by the test asserting `errors="replace"` survives. Both call
sites (`_load_qwen3` at line 192 and `transcribe_qwen3` at line 498) are
needed — validation and inference can run in different process lifetimes — and
the duplication is harmless given idempotence.

**Default model selection unchanged** — `@AppStorage("selectedModelID")` still
defaults to `"macos-speech"` (`AppState.swift:77`); the `?? availableModels[0]`
fallback (`AppState.swift:181`) still resolves to `macos-speech` because the
two TEA entries were inserted at indices 2-3, not at the head. `DEFAULT_MODEL`
/ `FALLBACK_MODEL` in `transcribe_server.py:108-109` are untouched, and
`resolve_model`'s Breeze short-circuit set at line 565 is unchanged. No
migration or persisted-value change. (Note: the repository's shipped default is
`macos-speech`, not Breeze, contrary to the Ask's phrasing; either way the
commit changes nothing here.)

Non-blocking observations:
- `transcribe_server.py:487`, the `model_path == spec["repo_id"]` arm of
  `_qwen3_transcribe_options`, is unreachable in practice:
  `require_ready_model_path` always hands `transcribe_qwen3` a directory
  string, never a repo id. Defensive, costs two lines.
- If a user ever points at a hand-placed TEA directory outside the Hugging
  Face cache, `_qwen3_transcribe_options` returns `{}` and the degrading
  Whisper prompt comes back. Not reachable through the app UI, since both
  entries are `isLocal: false` with a repo id.

## Minimality: PASS

Minimality: PASS

I tested three concrete reductions.

1. *Delete `_same_directory`, inline `left.resolve() == right.resolve()`.*
   Loses the `OSError` guard but still satisfies the Ask. This is a two-line
   saving on a helper with a test behind it and a matching pre-existing idiom;
   too small to block on.
2. *Delete `_qwen3_transcribe_options` and thread the already-known `spec`
   out of `require_ready_model_path`.* This is the strongest candidate: the
   qwen3 loop at `transcribe_server.py:589` already holds the matching
   `model_id`/`spec`, so the path→spec lookup is computed twice. But harvesting
   it means changing `require_ready_model_path`'s return type, which the
   Whisper branch and existing tests in `backend/test_model_validation.py` also
   depend on. That is a refactor of adjacent shared code, which scope
   discipline forbids. Keeping the lookup self-contained is the smaller change
   to the repository, even if it is marginally more code.
3. *Collapse the two `patch_transformers_mistral_kwarg()` call sites into
   one.* Not possible without moving it to import time, which would import
   `transformers` in every server start including the Whisper-only path. The
   current placement is the narrower choice.

No new dependencies, no renames, no reformatting. `scripts/probe-tea-asr.py`
(39 lines) is the measurement tool the Ask explicitly requires ("measure
speed") and duplicates only a one-line regex; acceptable.

## Conformance: PASS

Conformance: PASS

- `backend/model_manifest.json` — both entries carry a pinned 40-hex
  `revision` and a `required_files` map with one compact single-line object per
  file, byte `size`, `algorithm`, `digest`; `git-sha1` for small files and
  `sha256` for `model.safetensors`, exactly matching the `qwen3-asr-0.6b` and
  Breeze entries. `schema_version` untouched.
- Key order is the only nit: `transcribe_options` is placed between `repo_id`
  and `revision`, splitting the `repo_id`/`revision` pair that every other
  entry keeps adjacent. Cosmetic.
- `backend/test_tea_asr_support.py` follows the existing `backend/test_*.py`
  convention: stdlib `unittest`, `TestCase` classes with docstrings,
  `unittest.mock.patch`, `if __name__ == "__main__": unittest.main()`, and it
  is picked up by the existing `python3 -m unittest discover -s backend -p
  'test_*.py'` in `scripts/test-upgrade.sh:15` with no script change needed.
- No reformatting of unrelated lines anywhere in the diff; every hunk in
  `transcribe_server.py` and `AppState.swift` is additive or a targeted
  replacement.

## Verdict: PASS

Verdict: PASS

## Self-check

Self-check: 以下列出實際檢查的檔案、執行的命令，以及無法驗證的項目。

Inspected:
- `git show --stat c127ef0` and the full `git show c127ef0` diff.
- `/Users/schsu/Documents/Projects/speech/typelessmlx/backend/transcribe_server.py`
  lines 1-300 and 460-600 (the regex literal, `patch_transformers_mistral_kwarg`,
  `_load_qwen3`, `_remote_ready`, `_validate_remote_path`, `_same_directory`,
  `_qwen3_transcribe_options`, `transcribe_qwen3`, `transcribe`,
  `resolve_model`, `require_ready_model_path`).
- `/Users/schsu/Documents/Projects/speech/typelessmlx/backend/model_validation.py`
  in full, to confirm `check_ready_marker` binds the marker to `model_id` +
  `revision`, and that `cache_snapshot_path` is revision-addressed.
- `/Users/schsu/Documents/Projects/speech/typelessmlx/backend/test_tea_asr_support.py`
  in full.
- `/Users/schsu/Documents/Projects/speech/typelessmlx/backend/model_manifest.json`
  (header, both new entries, and a programmatic dump of every model's key
  order).
- `/Users/schsu/Documents/Projects/speech/typelessmlx/TypelessMLX/Sources/AppState.swift`
  lines 30-200.
- `/Users/schsu/Documents/Projects/speech/typelessmlx/scripts/probe-tea-asr.py`
  and `scripts/test-upgrade.sh`.

Commands run:
- `git show --stat c127ef0` / `git show c127ef0`
- two `python3 -c` one-liners printing `repr()` of the private-use regex
  literals in `transcribe_server.py` and `probe-tea-asr.py`, and of the test
  fixture string, because the characters are invisible in a normal diff
- `python3 -c` dumping per-model key order from the manifest
- `grep -rn "qwen3" TypelessMLX/Sources/ Tests/` — confirmed no Swift code
  hardcodes the old `qwen3-asr-0.6b` id anywhere except the model list entry
- `./scripts/test-upgrade.sh` — all Swift suites passed, then `Ran 25 tests ...
  OK` for the Python suites. No step failed, so no environment-only failure to
  report.

Could NOT verify:
- The pinned revisions `bda08df7...` / `98c58048...` and every per-file digest
  against the live Hugging Face Hub. I did no network access, so the manifest's
  trust anchors are taken as reported by the author.
- The real-world `transformers` 5.3.0 failure. The test reproduces the
  duplicate-keyword `TypeError` with a hand-built fake, and I confirmed the
  fake's shape is a faithful reproduction, but I did not confirm that
  `transformers.tokenization_utils_tokenizers.TokenizersBackend` is the actual
  module path in the installed version, nor that `fix_mistral_regex` is the
  only offending key.
- Every performance number in
  `docs/explain/2026-11-05-tea-asr-11-integration.html` (0.20s / 0.47s / 0.90s,
  peak memory). Reproducing them needs the ~5.7 GB of weights and the venv
  Python; I did not run `probe-tea-asr.py`. The report's own caveat that
  quality is unproven on two synthetic clips is honest and I did not try to
  improve on it.
- End-to-end behaviour with real weights: no actual TEA snapshot was
  downloaded, so the readiness-marker write, the manifest digest verification
  and the private-use stripping were all exercised against mocks only.
