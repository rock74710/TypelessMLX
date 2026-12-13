"""Compare the cached decoder to full-prefix Transformers with real MLX weights."""

import sys
from pathlib import Path

import torch
from cohere_kv import LIMIT, PROMPT, Decoder, load_weights
from torch.nn import functional as F
from transformers import AutoConfig


@torch.no_grad()
def check(root):
    torch.manual_seed(42)
    c = AutoConfig.from_pretrained(root)
    c.decoder_config._attn_implementation = "eager"
    model = Decoder(c).eval()
    load_weights(model, root)
    decoder = model.decoder
    memory = torch.randn(1, 64, 1024)
    mask = torch.arange(64)[None, :] < 23
    ids = torch.tensor([PROMPT])
    logits, cache, cross = model(memory, mask, ids)
    # Changing padded frames must not affect the initial distribution.
    changed = memory.clone()
    changed[:, 23:] *= -1
    torch.testing.assert_close(model(changed, mask, ids)[0], logits)
    for length in range(len(PROMPT), LIMIT + 1):
        y = decoder(
            input_ids=ids,
            encoder_hidden_states=memory,
            encoder_attention_mask=mask,
            use_cache=False,
        ).last_hidden_state
        expected = F.linear(y[:, -1], decoder.embed_tokens.weight)
        torch.testing.assert_close(logits, expected, atol=0.002, rtol=0.001)
        assert logits.argmax().item() == expected.argmax().item()
        if length == LIMIT:
            break
        token = torch.randint(4, 16384, (1, 1))
        ids = torch.cat([ids, token], dim=1)
        old = cache
        logits, cache = model(cross, mask, token, torch.tensor([length]), cache)
        assert torch.equal(cache[..., :length, :], old[..., :length, :])
        assert not cache[..., length + 1 :, :].count_nonzero()
    print("PASS: all 27 prefixes, audio padding and cache slot isolation")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
