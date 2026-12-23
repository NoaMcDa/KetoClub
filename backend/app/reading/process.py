"""Running a page's own process so that it can always be ended (#760).

:func:`subprocess.run` waits until the process ends or its timeout passes.
A read must also end when nobody waits for it any more, so :func:`run`
asks ``spent`` a few times a second and kills the process when it says so.
"""

import subprocess
import time
from collections.abc import Callable, Mapping, Sequence
from typing import Any, Final

POLL_SECONDS: Final = 0.25
"""How often a running process is checked against ``spent``."""


def run(
    arguments: Sequence[str],
    *,
    input: bytes,  # noqa: A002 - subprocess.run's own name
    timeout: float,
    env: Mapping[str, str],
    spent: Callable[[], bool] = lambda: False,
    **_: Any,
) -> subprocess.CompletedProcess[bytes]:
    """``arguments`` run with ``input`` on its standard input; its output,
    its errors dropped. Kills it and raises :class:`subprocess.TimeoutExpired`
    (whose ``output`` is what it wrote until then) once ``timeout`` seconds
    have passed or ``spent()`` is true. Takes :func:`subprocess.run`'s other
    arguments and ignores them, so it can stand in its place."""
    end = time.monotonic() + timeout
    pending: bytes | None = input
    with subprocess.Popen(
        list(arguments),
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        env=dict(env),
    ) as process:
        try:
            while True:
                left = end - time.monotonic()
                if left <= 0 or spent():
                    process.kill()
                    output, _errors = process.communicate()
                    raise subprocess.TimeoutExpired(
                        list(arguments), timeout, output=output
                    )
                try:
                    output, _errors = process.communicate(
                        pending, timeout=min(left, POLL_SECONDS)
                    )
                except subprocess.TimeoutExpired:
                    pending = None  # Already handed over.
                    continue
                return subprocess.CompletedProcess(
                    list(arguments), process.returncode, output, b""
                )
        except BaseException:
            process.kill()
            raise
