"""Export and run short Mandarin dictation with Cohere Transcribe 2.0 8-bit."""

import argparse
import asyncio
import json
import time
from pathlib import Path

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F
from transformers.models.cohere_asr_v2.modeling_cohere_asr_v2 import (
    CohereAsrV2Decoder,
    CohereAsrV2Encoder,
    apply_rotary_pos_emb,
    eager_attention_forward,
)

LIMIT = 32
PROMPT = [13764, 7, 4, 5, 221, 50]  # zh, verbatim
EOS = 3


def validate_snapshot(root):
    config = json.loads((root / "config.json").read_text())
    quant = config.get("quantization", {})
    decoder = config.get("decoder_config", {})
    encoder = config.get("encoder_config", {})
    if (
        config.get("model_type") != "cohere_asr_v2"
        or config.get("eos_token_id") != EOS
        or not config.get("tie_word_embeddings")
        or (quant.get("bits"), quant.get("group_size"), quant.get("mode"))
        != (8, 64, "affine")
        or (
            encoder.get("num_hidden_layers"),
            encoder.get("hidden_size"),
            encoder.get("subsampling_factor"),
        )
        != (48, 1280, 8)
        or (
            decoder.get("num_hidden_layers"),
            decoder.get("num_attention_heads"),
            decoder.get("num_key_value_heads"),
            decoder.get("head_dim"),
        )
        != (8, 8, 4, 128)
    ):
        raise ValueError("Expected mlx-community/cohere-transcribe-2.0-8bit")


class Encoder(nn.Module):
    def __init__(self, config):
        super().__init__()
        self.encoder = CohereAsrV2Encoder(config.encoder_config)
        self.decoder = nn.Module()
        self.decoder.proj = nn.Linear(1280, 1024, bias=False)

    def forward(self, features, mask):
        hidden = self.encoder(features, attention_mask=mask.bool()).last_hidden_state
        return self.decoder.proj(hidden)


def heads(x):
    return x.reshape(1, x.shape[1], -1, 128).transpose(1, 2)


def attend(layer, q, k, v, bias):
    out, _ = eager_attention_forward(layer, q, k, v, bias, scaling=layer.scaling)
    return layer.o_proj(out.flatten(2))


class Decoder(nn.Module):
    """Prefill creates both caches. Each subsequent call writes one text slot."""

    def __init__(self, config):
        super().__init__()
        self.decoder = CohereAsrV2Decoder(config.decoder_config)

    def forward(self, memory, mask, ids, position=None, cache=None):
        prefill = cache is None
        x = self.decoder.embed_tokens(ids)
        slots = torch.arange(LIMIT, dtype=torch.int32)
        positions = slots[: ids.shape[1]] if prefill else position
        cos, sin = self.decoder.rotary_emb(x, positions.reshape(1, -1))
        future = slots[None, :] > positions[:, None]
        causal = future.to(x.dtype)[None, None] * -65504.0
        padding = (mask == 0).to(x.dtype)[:, None, None, :] * -65504.0
        cross, updated = [], []
        for i, layer in enumerate(self.decoder.layers):
            a = layer.self_attn
            h = layer.input_layernorm(x)
            q = a.q_norm(heads(a.q_proj(h)))
            k = a.k_norm(heads(a.k_proj(h)))
            v = heads(a.v_proj(h))
            q, k = apply_rotary_pos_emb(q, k, cos, sin)
            if prefill:
                pad = (0, 0, 0, LIMIT - ids.shape[1])
                k, v = F.pad(k, pad), F.pad(v, pad)
            else:
                write = (slots == position)[None, None, :, None]
                k = torch.where(write, k, cache[2 * i])
                v = torch.where(write, v, cache[2 * i + 1])
            updated.extend((k, v))
            x = x + attend(a, q, k, v, causal)

            a = layer.encoder_attn
            q = a.q_norm(heads(a.q_proj(layer.post_attention_layernorm(x))))
            if prefill:
                k = a.k_norm(heads(a.k_proj(memory)))
                v = heads(a.v_proj(memory))
                cross.extend((k, v))
            else:
                k, v = memory[2 * i], memory[2 * i + 1]
            x = x + attend(a, q, k, v, padding)
            x = x + layer.mlp(layer.final_layernorm(x))
        logits = F.linear(self.decoder.norm(x[:, -1]), self.decoder.embed_tokens.weight)
        result = logits, torch.stack(updated)
        return (*result, torch.stack(cross)) if prefill else result


def load_weights(model, root):
    from safetensors import safe_open

    with safe_open(str(root / "model.safetensors"), framework="pt") as weights:
        keys = set(weights.keys())
        for name, target in model.state_dict().items():
            if name.endswith("num_batches_tracked"):
                continue
            key = "model." + name
            data = weights.get_tensor(key)
            if key.endswith(".weight") and key[:-6] + "scales" in keys:
                scale = weights.get_tensor(key[:-6] + "scales").float()
                bias = weights.get_tensor(key[:-6] + "biases").float()
                packed = data.view(torch.uint8).reshape(*scale.shape, 64)
                data = (packed.float() * scale[..., None] + bias[..., None]).flatten(-2)
            elif data.ndim >= 3:
                data = data.movedim(-1, 1)
            if data.shape != target.shape:
                raise ValueError(key)
            target.copy_(data)


def export(root, out, part):
    import coreai_torch as ct
    from transformers import AutoConfig

    c = AutoConfig.from_pretrained(root)
    c.encoder_config._attn_implementation = c.decoder_config._attn_implementation = (
        "eager"
    )
    torch.set_default_dtype(torch.float16)
    model = (Encoder(c) if part == "encoder" else Decoder(c)).eval()
    load_weights(model, root)

    def ones(n):
        return torch.ones(1, n, dtype=torch.int32)

    if part == "encoder":
        args = (torch.randn(1, 512, 128), ones(512))
        inputs, outputs = ["features", "mask"], ["encoded"]
    elif part == "prefill":
        args = (torch.randn(1, 64, 1024), ones(64), ones(len(PROMPT)))
        inputs, outputs = ["encoded", "mask", "ids"], ["logits", "updated", "cross"]
    else:
        args = (
            torch.randn(16, 1, 8, 64, 128),
            ones(64),
            ones(1),
            torch.tensor([len(PROMPT)], dtype=torch.int32),
            torch.zeros(16, 1, 4, LIMIT, 128),
        )
        inputs, outputs = (
            ["cross", "mask", "ids", "position", "cache"],
            ["logits", "updated"],
        )
    ep = torch.export.export(model, args).run_decompositions(ct.get_decomp_table())
    cv = ct.TorchConverter(mode=ct.TorchConverter.Mode.RELEASE)
    cv.add_exported_program(
        ep, entrypoint_name="predict", input_names=inputs, output_names=outputs
    )
    cv.to_coreai().save_asset(out / (part + ".aimodel"))


async def benchmark(args):
    from coreai.runtime import AIModel, ComputeUnitKind, NDArray, SpecializationOptions
    from opencc import OpenCC
    from scipy.io.wavfile import read
    from tokenizers import Tokenizer
    from transformers import CohereAsrFeatureExtractor

    cc = OpenCC("s2tw")
    tok = Tokenizer.from_file(str(args.root / "tokenizer.json"))
    prompt_tokens = [
        "▁",
        "<|startofcontext|>",
        "<|startoftranscript|>",
        "<|pnc|>",
        "<|verbatim|>",
        "<|zh|>",
    ]
    if [tok.token_to_id(token) for token in prompt_tokens] != PROMPT:
        raise ValueError("Unexpected Mandarin prompt vocabulary")
    config = json.loads((args.root / "processor_config.json").read_text())
    fe = CohereAsrFeatureExtractor(**config["feature_extractor"])
    options = SpecializationOptions.from_preferred_compute_unit_kind(
        ComputeUnitKind.gpu()
    )
    models = [
        await AIModel.load((args.out / (n + ".aimodel")).resolve(), options)
        for n in ("encoder", "prefill", "step")
    ]
    encoder, prefill, step = [m.load_function("predict") for m in models]

    def ints(values):
        return NDArray(np.array(values, dtype=np.int32))

    for path in args.wav:
        for trial in range(args.repeat):
            start = time.perf_counter()
            rate, a = read(path)
            if rate != 16000 or a.ndim != 1 or a.dtype != np.int16 or len(a) < 400:
                raise ValueError(
                    "Expected mono 16 kHz PCM16 WAV with at least 400 samples"
                )
            torch.manual_seed(42)
            x = fe(
                a.astype("float32") / 32768, sampling_rate=rate, return_tensors="pt"
            ).input_features.numpy()
            length = x.shape[1]
            if length > 512:
                raise ValueError("Clip exceeds 512 feature frames")
            x = np.pad(x, ((0, 0), (0, 512 - length), (0, 0))).astype("float16")
            mask = ints(np.arange(64)[None, :] * 8 < length)
            t0 = time.perf_counter()
            encoded = await encoder(
                {"features": NDArray(x), "mask": ints(np.arange(512)[None, :] < length)}
            )
            t1 = time.perf_counter()
            state = await prefill(
                {"encoded": encoded["encoded"], "mask": mask, "ids": ints([PROMPT])}
            )
            cross = state["cross"]
            t2 = time.perf_counter()
            tokens = []
            while True:
                logits = state["logits"].numpy()
                if not np.isfinite(logits).all():
                    raise ArithmeticError("Non-finite decoder output")
                token = int(logits.argmax())
                if token == EOS:
                    break
                pos = len(PROMPT) + len(tokens)
                if pos >= LIMIT:
                    raise ValueError("No EOS within decoder capacity")
                tokens.append(token)
                state = await step(
                    {
                        "cross": cross,
                        "mask": mask,
                        "ids": ints([[token]]),
                        "position": ints([pos]),
                        "cache": state["updated"],
                    }
                )
            raw = tok.decode(tokens)
            text = cc.convert(raw)
            end = time.perf_counter()
            print(
                json.dumps(
                    {
                        "file": path.name,
                        "trial": trial,
                        "raw": raw,
                        "text": text,
                        "tokens": tokens,
                        "total": end - start,
                        "encoder": t1 - t0,
                        "prefill": t2 - t1,
                        "decode": end - t2,
                    },
                    ensure_ascii=False,
                ),
                flush=True,
            )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "root",
        type=Path,
        help="Local mlx-community/cohere-transcribe-2.0-8bit snapshot",
    )
    parser.add_argument("out", type=Path)
    parser.add_argument("--export", choices=["encoder", "prefill", "step", "all"])
    parser.add_argument("--repeat", type=int, default=1)
    parser.add_argument("--wav", nargs="+", type=Path)
    args = parser.parse_args()
    if not (args.export or args.wav) or args.repeat < 1:
        parser.error("Choose --export or --wav, with positive --repeat")
    validate_snapshot(args.root)
    torch.set_grad_enabled(False)
    if args.export:
        args.out.mkdir(parents=True, exist_ok=True)
        for part in (
            ["encoder", "prefill", "step"] if args.export == "all" else [args.export]
        ):
            export(args.root, args.out, part)
        torch.set_default_dtype(torch.float32)
    if args.wav:
        asyncio.run(benchmark(args))
