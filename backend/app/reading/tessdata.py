"""The Tesseract models photographs are read with: ``tessdata_best`` (#571).

The owner decided on 2026-12-16 that the photo reader is Tesseract with the
``tessdata_best`` models only (``architecture.md`` D36). This module pins
them: the two files ``heb+eng`` needs, each by its sha256, at one commit of
github.com/tesseract-ocr/tessdata_best (Apache-2.0); and it names the folder
the server reads them from when ``TESSDATA_DIR`` is empty.

``tools/fetch_tessdata.py`` fills that folder on a developer's machine, and
the container image puts the same files there (``backend/Dockerfile``, whose
pins ``tests/test_image_files.py`` keeps equal to these). Nothing here makes
a network request.
"""

from pathlib import Path
from typing import Final

SOURCE_COMMIT: Final = "e2aad9b983032bb1beff9133104a67cdbb87ca4d"
"""The tessdata_best commit tagged 4.1.0. Its ``heb`` and ``eng`` files last
changed in 2017 and are the ones #571 measured (the same sha256)."""

BEST_MODELS: Final[dict[str, str]] = {
    "heb.traineddata": (
        "dbaa827aea6bc21215638447f17783a1004987c2d0bf5573d111fee397abdae5"
    ),
    "eng.traineddata": (
        "8280aed0782fe27257a68ea10fe7ef324ca0f8d85bd2fd145d1c2b560bcb66ba"
    ),
}
"""Each model file by name, with its sha256: 3,704,077 and 15,400,601 bytes."""

DEFAULT_DIR: Final = Path(__file__).resolve().parents[2] / "tessdata_best"
"""Where the models are read from when ``TESSDATA_DIR`` is empty: beside
``app/``, so ``backend/tessdata_best`` (git-ignored) on a developer's machine
and ``/srv/tessdata_best`` in the image."""


def model_url(name: str) -> str:
    """The address one model file is fetched from, at :data:`SOURCE_COMMIT`."""
    return (
        "https://raw.githubusercontent.com/tesseract-ocr/tessdata_best/"
        f"{SOURCE_COMMIT}/{name}"
    )


def holds_models(folder: Path) -> bool:
    """Whether ``folder`` has a file for every model in :data:`BEST_MODELS`.
    Their bytes are not hashed: the fetch tool and the image build did that
    before writing them. A folder that cannot be looked into (no permission)
    holds none: this never raises."""
    try:
        return all((folder / name).is_file() for name in BEST_MODELS)
    except OSError:
        return False
