"""export_onnx.py without weights, data or a network: the card writer on a fake run folder, and the refusals.

    ml/.venv/Scripts/python.exe -m pytest ml/tags
    ml/.venv/Scripts/python.exe -m unittest discover -s ml/tags -p "test_*.py"

The fake run has a synthetic dev_outputs.npz, a five-word tokenizer, an empty best.pt and a model.onnx that is not a
graph: nothing here loads a model, so neither torch, onnx nor onnxruntime is needed.
"""
import contextlib
import hashlib
import io
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import export_onnx as ex  # noqa: E402
from derive import FACTS, FLAGS, ITEM_TYPES  # noqa: E402
from step9_metrics import LABELS, RULES, fit  # noqa: E402

EXAMPLE = HERE / "fixtures" / "model_card_example.json"
FAKE_GRAPH = b"not an onnx graph, only bytes to hash"


def make_tokenizer(folder):
    """A five-word WordLevel tokenizer saved as tokenizer.json, with a tokenizer_config.json naming its pad token."""
    from tokenizers import Tokenizer, models, pre_tokenizers

    tok = Tokenizer(models.WordLevel({"<pad>": 0, "<unk>": 1, "steak": 2, "salad": 3, "fries": 4}, unk_token="<unk>"))
    tok.pre_tokenizer = pre_tokenizers.Whitespace()
    folder.mkdir(parents=True, exist_ok=True)
    tok.save(str(folder / "tokenizer.json"))
    (folder / "tokenizer_config.json").write_text(json.dumps({"pad_token": "<pad>", "padding_side": "right"}), encoding="utf-8")


def make_run(root, version="v2", heads="tags", n=240, seed=0, data="train_data_fake.jsonl"):
    """A run folder and a tags folder holding its data file, both under root. Returns (run, tags_dir)."""
    rng = np.random.default_rng(seed)
    run = root / "runs" / f"tags_{version}_{heads}_r9" / "seed_7"
    tags_dir = root / "tags"
    run.mkdir(parents=True); tags_dir.mkdir(parents=True, exist_ok=True)
    config = {"model": "jhu-clsp/mmBERT-small", "version": version, "heads": heads, "seed": 7, "data": data, "mix_strip": True,
              "max_length": 1024, "pooling": "mean", "dropout": 0.1, "dev_rows": n}
    (run / "config.json").write_text(json.dumps(config), encoding="utf-8")
    (run / "best.json").write_text(json.dumps({"epoch": 5, "dev_macro_f1": 0.9}), encoding="utf-8")
    (run / "best.pt").write_bytes(b"")
    make_tokenizer(run / "tokenizer")
    ids = np.array([f"d{k}" for k in range(n)])
    truth = rng.integers(0, 4, n)
    colour = rng.normal(0, 1, (n, 4)); colour[np.arange(n), truth] += 2.5
    tf, tl = rng.random((n, len(FACTS))) < 0.3, rng.random((n, len(FLAGS))) < 0.2
    np.savez(run / "dev_outputs.npz", ids=ids, colour=colour, rule=rng.normal(0, 1, (n, len(RULES[version]))),
             type=rng.normal(0, 1, (n, len(ITEM_TYPES))), facts=rng.normal(0, 1, tf.shape) + np.where(tf, 2.0, -2.0),
             flags=rng.normal(0, 1, tl.shape) + np.where(tl, 2.0, -2.0))
    with open(tags_dir / data, "w", encoding="utf-8") as f:
        for k, i in enumerate(ids):
            label = LABELS[truth[k]]
            f.write(json.dumps({"id": str(i), "split": "dev", "text": f"dish {k}", "v2": [label, "G1"], "v3": [label, "G1"],
                                "facts": [x for j, x in enumerate(FACTS) if tf[k, j]], "flags": [x for j, x in enumerate(FLAGS) if tl[k, j]]}) + "\n")
        f.write(json.dumps({"id": "t0", "split": "train", "text": "train dish", "v2": ["nonKeto", "R1"], "v3": ["nonKeto", "R1"], "facts": [], "flags": []}) + "\n")
    return run, tags_dir


def make_out(root, run):
    """An output folder holding what the export writes before the card: a fake model.onnx and the copied tokenizer."""
    out = root / "out"
    out.mkdir()
    (out / "model.onnx").write_bytes(FAKE_GRAPH)
    shutil.copyfile(run / "tokenizer" / "tokenizer.json", out / "tokenizer.json")
    return out


PARITY = {"dishes": 512, "tolerance": 0.001,
          "batch_1": {"max_abs_diff": {h: 1e-5 for h in ex.OUTPUTS}, "decision_changes": {h: 0 for h in ex.OUTPUTS}, "passed": True},
          "batch_8": {"max_abs_diff": {h: 1e-5 for h in ex.OUTPUTS}, "decision_changes": {h: 0 for h in ex.OUTPUTS}, "passed": True},
          "seed": 515, "tokenizer": {"texts": 513, "mismatches": 0, "long_text_tokens": 1100, "long_text_truncated_to": 1024, "passed": True}}
LIBRARIES = {"torch": "2.6.0", "transformers": "4.57.6", "tokenizers": "0.22.2", "onnx": "1.0.0", "onnxruntime": "1.0.0", "numpy": "2.5.4"}


def shape(value):
    """The structure of a JSON value: dict keys in order, list element shapes, and a type name for each scalar."""
    if isinstance(value, dict):
        return {k: shape(v) for k, v in value.items()}
    if isinstance(value, list):
        return [shape(v) for v in value]
    if isinstance(value, bool):
        return "bool"
    if isinstance(value, (int, float)):
        return "number"
    return type(value).__name__


class Folder(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def card(self, version="v2"):
        run, tags_dir = make_run(self.root, version=version)
        out = make_out(self.root, run)
        card = ex.build_card(run, out, name="keton", model_version="0.4", parity=PARITY, tags_dir=tags_dir, libraries=LIBRARIES)
        return card, run, out, tags_dir


class CardWriterTest(Folder):
    def test_names_version_and_precision(self):
        card, *_ = self.card()
        self.assertEqual((card["name"], card["version"], card["precision"]), ("keton", "0.4", "fp32"))
        self.assertEqual((card["mode"], card["label_set"]), ("restaurant", "v2"))
        self.assertEqual(card["schema"], ex.CARD_SCHEMA)

    def test_delivery_mode_for_a_v3_run(self):
        card, *_ = self.card("v3")
        self.assertEqual(card["mode"], "delivery")
        self.assertEqual(card["outputs"][1]["labels"], RULES["v3"])
        self.assertEqual(len(card["outputs"][1]["labels"]), 17)

    def test_five_outputs_in_order_with_their_lists(self):
        card, *_ = self.card()
        self.assertEqual([o["name"] for o in card["outputs"]], ["colour", "rule", "type", "facts", "flags"])
        self.assertEqual([o["labels"] for o in card["outputs"]], [LABELS, RULES["v2"], list(ITEM_TYPES), list(FACTS), list(FLAGS)])
        self.assertEqual([o["activation"] for o in card["outputs"]], ["softmax", "softmax", "softmax", "sigmoid", "sigmoid"])
        self.assertEqual([i["name"] for i in card["inputs"]], ["input_ids", "attention_mask"])
        self.assertTrue(all(i["dtype"] == "int64" for i in card["inputs"]))

    def test_numbers_are_fitted_from_the_run_given(self):
        card, run, _, tags_dir = self.card()
        config = ex.check_run(run)
        dev, rows = ex.read_dev(run, config, tags_dir)
        want = fit(dev, rows, "v2")
        self.assertEqual(card["temperature"], want["temperature"])
        self.assertEqual(card["thresholds"], want["thresholds"])
        self.assertEqual(card["green_threshold"], want["green_threshold"])
        self.assertEqual(list(card["thresholds"]), list(FACTS) + list(FLAGS))
        self.assertFalse((tags_dir / "EVAL.json").exists())

    def test_files_are_hashed_and_measured(self):
        card, run, out, tags_dir = self.card()
        self.assertEqual(card["onnx"]["sha256"], hashlib.sha256(FAKE_GRAPH).hexdigest())
        self.assertEqual(card["onnx"]["bytes"], len(FAKE_GRAPH))
        self.assertEqual(card["onnx"]["opset"], ex.OPSET)
        self.assertEqual(card["tokenizer"]["sha256"], hashlib.sha256((out / "tokenizer.json").read_bytes()).hexdigest())
        self.assertEqual((card["tokenizer"]["pad_token"], card["tokenizer"]["pad_token_id"]), ("<pad>", 0))
        self.assertEqual(card["training"]["data_sha256"], hashlib.sha256((tags_dir / "train_data_fake.jsonl").read_bytes()).hexdigest())
        self.assertEqual(card["training"]["run"], "tags_v2_tags_r9/seed_7")
        self.assertEqual(card["training"]["dev_rows"], 240)

    def test_settings_of_the_run(self):
        card, *_ = self.card()
        self.assertEqual((card["max_length"], card["pooling"], card["base_model"]), (1024, "mean", "jhu-clsp/mmBERT-small"))
        self.assertEqual(card["text_format_version"], ex.TEXT_FORMAT_VERSION)
        self.assertEqual(card["dev_metrics"]["n"], 240)
        self.assertTrue(0 <= card["dev_metrics"]["accuracy"] <= 1)

    def test_written_card_is_utf8_json(self):
        card, _, out, _ = self.card()
        path = ex.write_card(card, out)
        self.assertEqual(json.loads(path.read_text(encoding="utf-8")), card)
        self.assertEqual(sorted(p.name for p in out.iterdir()), sorted(ex.BUNDLE))

    def test_example_fixture_has_the_schema_of_a_written_card(self):
        card, *_ = self.card()
        example = json.loads(EXAMPLE.read_text(encoding="utf-8"))
        self.assertEqual(shape(example), shape(json.loads(json.dumps(card))))
        self.assertEqual((example["name"], example["version"], example["precision"]), ("keton", "0.4", "fp32"))


class RefusalTest(Folder):
    def refused(self, run, out=None):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            code = ex.main(["--run", str(run), "--out", str(out or self.root / "bundle")])
        self.assertEqual(code, 2)
        return err.getvalue()

    def test_a_base_run(self):
        run, _ = make_run(self.root, heads="base")
        with self.assertRaisesRegex(ex.RunRefused, "base"):
            ex.check_run(run)
        self.assertIn("base", self.refused(run))

    def test_a_run_with_no_dev_outputs(self):
        run, _ = make_run(self.root)
        (run / "dev_outputs.npz").unlink()
        with self.assertRaisesRegex(ex.RunRefused, "dev_outputs.npz"):
            ex.check_run(run)
        self.assertIn("dev_outputs.npz", self.refused(run))

    def test_a_run_with_no_weights(self):
        run, _ = make_run(self.root)
        (run / "best.pt").unlink()
        self.assertIn("best.pt", self.refused(run))

    def test_an_output_folder_that_is_not_empty(self):
        run, _ = make_run(self.root)
        out = self.root / "bundle"; out.mkdir(); (out / "stale.txt").write_text("x")
        self.assertIn("not an empty folder", self.refused(run, out))

    def test_dev_outputs_that_do_not_match_the_data_file(self):
        run, tags_dir = make_run(self.root)
        lines = (tags_dir / "train_data_fake.jsonl").read_text(encoding="utf-8").splitlines()
        (tags_dir / "train_data_fake.jsonl").write_text("\n".join(lines[1:]) + "\n", encoding="utf-8")
        with self.assertRaisesRegex(ex.RunRefused, "dev rows"):
            ex.read_dev(run, ex.check_run(run), tags_dir)

    def test_there_is_no_quantisation_or_precision_option(self):
        options = {s for a in ex.parser()._actions for s in a.option_strings}
        self.assertEqual(options, {"-h", "--help", "--run", "--out", "--name", "--model-version"})
        self.assertEqual(ex.PRECISION, "fp32")

    def test_the_run_has_no_default(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            ex.parser().parse_args(["--out", "x"])


class ListsTest(unittest.TestCase):
    def test_step9_lists_equal_the_training_lists(self):
        try:
            import train_tags
        except ImportError as e:            # train_tags needs torch and transformers
            self.skipTest(f"train_tags cannot be imported: {e}")
        self.assertEqual(LABELS, train_tags.LABELS)
        self.assertEqual(RULES, train_tags.RULES)
        self.assertEqual(ex.OUTPUTS, train_tags.HEADS)


if __name__ == "__main__":
    unittest.main()
