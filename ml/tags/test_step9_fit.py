"""step9_metrics.fit on small synthetic dev outputs: no weights, no data, no network.

    ml/.venv/Scripts/python.exe -m pytest ml/tags
    ml/.venv/Scripts/python.exe -m unittest discover -s ml/tags -p "test_*.py"
"""
import sys
import unittest
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from derive import FACTS, FLAGS  # noqa: E402
from step9_metrics import GREEN_GRID, LABELS, THRESHOLD_GRID, fit  # noqa: E402


def synthetic(n=400, seed=0, version="v2"):
    """Dev outputs whose logits lean towards the truth, and the matching rows by id."""
    rng = np.random.default_rng(seed)
    ids = np.array([f"d{k}" for k in range(n)])
    truth = rng.integers(0, 4, n)
    colour = rng.normal(0, 1, (n, 4)); colour[np.arange(n), truth] += 2.5
    tf = rng.random((n, len(FACTS))) < 0.3
    tf[:, FACTS.index("missing_info")] = False        # one fact with no positive on dev: its threshold is 0.5
    tl = rng.random((n, len(FLAGS))) < 0.2
    facts = rng.normal(0, 1, tf.shape) + np.where(tf, 2.0, -2.0)
    flags = rng.normal(0, 1, tl.shape) + np.where(tl, 2.0, -2.0)
    rows = {i: {version: [LABELS[truth[k]], "G1"], "facts": [f for j, f in enumerate(FACTS) if tf[k, j]],
                "flags": [f for j, f in enumerate(FLAGS) if tl[k, j]]} for k, i in enumerate(ids)}
    dev = {"ids": ids, "colour": colour, "rule": rng.normal(0, 1, (n, 16)), "type": rng.normal(0, 1, (n, 5)), "facts": facts, "flags": flags}
    return dev, rows


class FitTest(unittest.TestCase):
    def test_returns_the_three_fitted_things(self):
        dev, rows = synthetic()
        out = fit(dev, rows, "v2")
        self.assertEqual(set(out), {"temperature", "thresholds", "green_threshold"})

    def test_temperature_is_inside_its_bounds(self):
        for seed in range(3):
            dev, rows = synthetic(seed=seed)
            t = fit(dev, rows, "v2")["temperature"]
            self.assertIsInstance(t, float)
            self.assertTrue(0.5 <= t <= 10, t)

    def test_seventeen_thresholds_on_the_grid_in_name_order(self):
        dev, rows = synthetic()
        thr = fit(dev, rows, "v2")["thresholds"]
        self.assertEqual(list(thr), list(FACTS) + list(FLAGS))
        self.assertEqual(len(thr), 17)
        grid = {round(float(g), 2) for g in THRESHOLD_GRID}
        self.assertEqual(min(grid), 0.05); self.assertEqual(max(grid), 0.95); self.assertEqual(len(grid), 19)
        for name, t in thr.items():
            self.assertIsInstance(t, float)
            self.assertIn(t, grid, name)

    def test_a_name_with_no_positive_on_dev_gets_one_half(self):
        dev, rows = synthetic()
        self.assertEqual(fit(dev, rows, "v2")["thresholds"]["missing_info"], 0.5)

    def test_green_threshold_is_on_its_grid(self):
        dev, rows = synthetic()
        g = fit(dev, rows, "v2")["green_threshold"]
        grid = {round(float(x), 2) for x in GREEN_GRID}
        self.assertEqual(min(grid), 0.30); self.assertEqual(max(grid), 0.99); self.assertEqual(len(grid), 70)
        self.assertIsInstance(g, float)
        self.assertIn(g, grid)

    def test_reads_the_labels_of_the_version_given(self):
        dev, rows = synthetic(version="v3")
        out = fit(dev, rows, "v3")
        self.assertTrue(0.5 <= out["temperature"] <= 10)
        with self.assertRaises(KeyError):
            fit(dev, rows, "v2")

    def test_a_base_run_has_no_thresholds(self):
        dev, rows = synthetic()
        dev = {"ids": dev["ids"], "colour": dev["colour"]}
        out = fit(dev, rows, "v2", tags=False)
        self.assertEqual(out["thresholds"], {})

    def test_is_deterministic(self):
        dev, rows = synthetic()
        self.assertEqual(fit(dev, rows, "v2"), fit(dev, rows, "v2"))


if __name__ == "__main__":
    unittest.main()
