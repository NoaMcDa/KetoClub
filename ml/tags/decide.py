"""Colour from the model's predicted tags, done properly: the tree is applied to probabilities, not to thresholded tags.

Nothing here is tuned. Every combination of the 12 facts (4,096), of "some kitchen-check flag is set" (2) and of the
item type (5) is run through derive() once per version; a dish's probability of a colour is then the total probability
of the combinations that give that colour, with the facts, the flags and the type taken as independent.

  soft_tree(ptype, pfacts, pflags, v3)                    -> (n, 4) colour probabilities
  soft_tree(..., consistent=True)                         -> the same, with the combinations the rules forbid removed
  map_tree(ptype, pfacts, pflags, v3)                     -> (n,) colour of the most probable allowed combination
"""
import sys
from functools import lru_cache
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from derive import CHECKS, FACTS, FLAGS, ITEM_TYPES, consistency, derive  # noqa: E402

LABELS = ["orderAsIs", "modifiable", "nonKeto", "notADish"]
BITS = ((np.arange(1 << len(FACTS))[:, None] >> np.arange(len(FACTS))) & 1).astype(np.float32)      # (4096, 12)
CHECK_IDX = [i for i, f in enumerate(FLAGS) if f in CHECKS]
ONE_CHECK = sorted(CHECKS)[0]


@lru_cache(maxsize=None)
def tables(v3):
    """outcome[t, c, combo] = colour index; allowed[t, combo] = the combination breaks no consistency rule."""
    out = np.zeros((len(ITEM_TYPES), 2, len(BITS)), dtype=np.int8); ok = np.zeros((len(ITEM_TYPES), len(BITS)), dtype=bool)
    for k, row in enumerate(BITS):
        facts = [f for f, b in zip(FACTS, row) if b]
        for t, name in enumerate(ITEM_TYPES):
            ok[t, k] = not consistency(name, facts, [])
            for c in (0, 1):
                out[t, c, k] = LABELS.index(derive(name, facts, [ONE_CHECK] if c else [], v3)[0])
    return out, ok


def _combo_logp(pfacts):
    p = np.clip(pfacts, 1e-6, 1 - 1e-6).astype(np.float32)
    return np.log(p) @ BITS.T + np.log(1 - p) @ (1 - BITS).T                                          # (n, 4096)


def soft_tree(ptype, pfacts, pflags, v3, consistent=False):
    out, ok = tables(bool(v3))
    pc = 1 - np.prod(1 - pflags[:, CHECK_IDX], axis=1)                                                # P(some kitchen-check flag)
    pcombo = np.exp(_combo_logp(pfacts))
    res = np.zeros((len(ptype), 4), dtype=np.float64)
    for t in range(len(ITEM_TYPES)):
        w = pcombo * ok[t] if consistent else pcombo
        for c, pcv in ((0, 1 - pc), (1, pc)):
            onehot = np.eye(4, dtype=np.float32)[out[t, c]]                                           # (4096, 4)
            res += (ptype[:, t] * pcv)[:, None] * (w @ onehot)
    return res / res.sum(1, keepdims=True)


def map_tree(ptype, pfacts, pflags, v3):
    out, ok = tables(bool(v3))
    lp = _combo_logp(pfacts); c = (1 - np.prod(1 - pflags[:, CHECK_IDX], axis=1) >= 0.5).astype(int)
    best, colour = np.full(len(ptype), -np.inf), np.zeros(len(ptype), dtype=int)
    for t in range(len(ITEM_TYPES)):
        s = np.where(ok[t], lp, -np.inf); k = s.argmax(1); val = s[np.arange(len(k)), k] + np.log(np.clip(ptype[:, t], 1e-9, 1))
        better = val > best
        best[better] = val[better]; colour[better] = out[t, c[better], k[better]]
    return colour
