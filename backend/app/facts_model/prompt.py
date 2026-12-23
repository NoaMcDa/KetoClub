"""What a model is sent: the instructions and one menu's dishes.

The instructions are ``prompt.md`` beside this file, one file the owner
edits, sent apart from the dishes in the provider's own field for them; a
leading ``<!-- ... -->`` comment in it is a note to her and is not sent.
The same instructions go to every model, so a difference in the bake-off's
report is the model's, and the server sends exactly what was measured.

A dish is written as the four Hebrew-labelled lines Keton reads
(:func:`app.model.dish_text.dish_text`), under the request's own short id.
The model that learns from these answers later reads that same text.
"""

from collections.abc import Sequence
from pathlib import Path
from typing import Final

from app.model.dish_input import KetonDishInput
from app.model.dish_text import dish_text

PROMPT_PATH: Final = Path(__file__).with_name("prompt.md")
"""The system prompt's file."""

_COMMENT_OPEN: Final = "<!--"
_COMMENT_CLOSE: Final = "-->"


def system_prompt(path: Path = PROMPT_PATH) -> str:
    """The instructions at ``path``, without their leading comment."""
    text = path.read_text(encoding="utf-8").lstrip()
    if text.startswith(_COMMENT_OPEN) and _COMMENT_CLOSE in text:
        text = text.split(_COMMENT_CLOSE, 1)[1]
    return text.strip() + "\n"


def user_message(dishes: Sequence[tuple[str, KetonDishInput]]) -> str:
    """``dishes``, each under its short id, and nothing that names the menu
    or the ids they have outside the request.

    :func:`~app.model.dish_text.dish_text` makes each field one line, so a
    dish's own words can never open a new ``[d2]`` block.
    """
    blocks = [f"[{local}]\n{dish_text(dish)}" for local, dish in dishes]
    count = len(blocks)
    noun = "dish" if count == 1 else "dishes"
    return f"{count} {noun} of one menu follow.\n\n" + "\n\n".join(blocks) + "\n"
