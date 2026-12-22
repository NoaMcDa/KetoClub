"""What a model is sent: the instructions and one menu's dishes.

The instructions are ``prompt.md`` beside this file, one file the owner
edits; a leading ``<!-- ... -->`` comment in it is a note to her and is not
sent. The same instructions go to every model, so a difference in the
report is the model's.

A dish is written as the four Hebrew-labelled lines Keton reads
(:func:`app.model.dish_text.dish_text`), under the request's own short id.
The model that learns from these answers later reads that same text.
"""

from pathlib import Path
from typing import Final

from app.facts_bakeoff.dishes import MenuRequest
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


def user_message(request: MenuRequest) -> str:
    """The dishes of ``request``, each under its short id, and nothing that
    names the menu or the file's own ids."""
    blocks = [
        f"[{local}]\n{dish_text(dish.dish)}"
        for local, dish in zip(request.local_ids(), request.dishes, strict=True)
    ]
    count = len(blocks)
    noun = "dish" if count == 1 else "dishes"
    return f"{count} {noun} of one menu follow.\n\n" + "\n\n".join(blocks) + "\n"
