"""The contact form's rules (contact.rules, architecture.md D102), on the
Firestore emulator, through the same REST address the app writes to.

    FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \\
      python3 -m unittest test_contact_rules

With no emulator the tests are skipped; FIRESTORE_EMULATOR_REQUIRED, which
CI sets, makes that a failure. The message is test/fixtures/contact/commit.json,
which the app's own test compares with what it sends.

Standard library only.
"""

from __future__ import annotations

import copy
import json
import os
import unittest
import urllib.error
import urllib.request
import uuid
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
HOST = os.environ.get("FIRESTORE_EMULATOR_HOST", "")
FIXTURE = HERE.parent.parent / "test/fixtures/contact/commit.json"


def call(method: str, path: str, body: object = None, *, owner: bool = False) -> int:
    """The status of one request to the emulator. ``owner`` skips the rules,
    as Firebase's console does."""
    request = urllib.request.Request(
        f"http://{HOST}{path}",
        method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Content-Type": "text/plain"}
        | ({"Authorization": "Bearer owner"} if owner else {}),
    )
    # The emulator is on this machine: never through a proxy.
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(request, timeout=30) as response:
            return int(response.status)
    except urllib.error.HTTPError as error:
        error.close()
        return error.code


class ContactRulesTest(unittest.TestCase):
    """What the open internet may do to the contact form's database."""

    def setUp(self) -> None:
        if not HOST:
            if os.environ.get("FIRESTORE_EMULATOR_REQUIRED"):
                self.fail("FIRESTORE_EMULATOR_HOST is not set")
            self.skipTest("no Firestore emulator")
        self.project = f"contact-{uuid.uuid4().hex[:12]}"
        self.documents = f"/v1/projects/{self.project}/databases/(default)/documents"
        rules = (HERE / "contact.rules").read_text(encoding="utf-8")
        self.assertEqual(
            200,
            call(
                "PUT",
                f"/emulator/v1/projects/{self.project}:securityRules",
                {"rules": {"files": [{"name": "contact.rules", "content": rules}]}},
            ),
        )

    def commit(
        self,
        fields: dict[str, Any] | None = None,
        *,
        without: str = "",
        name: str = "contact_messages/" + "A" * 20,
        write: dict[str, Any] | None = None,
    ) -> int:
        """Sends the app's message with ``fields`` changed, ``without`` one
        left out, and ``write`` merged into the write."""
        body = copy.deepcopy(json.loads(FIXTURE.read_text(encoding="utf-8")))
        [only] = body["writes"]
        only["update"]["name"] = f"{self.documents.removeprefix('/v1/')}/{name}"
        only["update"]["fields"] |= fields or {}
        only["update"]["fields"].pop(without, None)
        for key, value in (write or {}).items():
            if value is None:
                del only[key]
            else:
                only[key] = value
        return call("POST", f"{self.documents}:commit", body)

    def test_the_apps_message_is_kept(self) -> None:
        self.assertEqual(200, self.commit())

    def test_a_message_without_an_address_is_kept(self) -> None:
        self.assertEqual(200, self.commit(without="reply_to"))

    def test_the_longest_message_is_kept_and_one_more_is_not(self) -> None:
        self.assertEqual(200, self.commit({"message": text("א" * 4000)}))
        self.assertEqual(
            403,
            self.commit(
                {"message": text("א" * 4001)}, name="contact_messages/" + "B" * 20
            ),
        )

    def test_nothing_else_is_kept(self) -> None:
        for what, status in {
            "an empty message": self.commit({"message": text("")}),
            "a message that is a number": self.commit(
                {"message": {"integerValue": "1"}}
            ),
            "no message": self.commit(without="message"),
            "no subject": self.commit(without="kind"),
            "an unknown subject": self.commit({"kind": text("spam")}),
            "no language": self.commit(without="language"),
            "an unknown language": self.commit({"language": text("xx")}),
            "a field of its own": self.commit({"extra": text("x")}),
            "an address that is none": self.commit({"reply_to": text("someone")}),
            "a long address": self.commit({"reply_to": text("a" * 250 + "@b.co")}),
            "an address that is a map": self.commit(
                {"reply_to": {"mapValue": {"fields": {}}}}
            ),
            "a time of its own": self.commit(
                {"sent_at": {"timestampValue": "2020-01-01T00:00:00Z"}},
                write={"updateTransforms": None},
            ),
            "no time": self.commit(write={"updateTransforms": None}),
            "a name of its own": self.commit(name="contact_messages/hello"),
            "another collection": self.commit(name="other/" + "A" * 20),
            "a collection under a message": self.commit(
                name="contact_messages/" + "A" * 20 + "/more/" + "A" * 20
            ),
        }.items():
            with self.subTest(what):
                self.assertEqual(403, status)

    def test_a_message_cannot_be_read_listed_changed_or_deleted(self) -> None:
        self.assertEqual(200, self.commit())
        messages = f"{self.documents}/contact_messages"
        one = f"{messages}/{'A' * 20}"
        # It is there: the owner's console sees it.
        self.assertEqual(200, call("GET", one, owner=True))
        query = {"structuredQuery": {"from": [{"collectionId": "contact_messages"}]}}
        for what, status in {
            "read": call("GET", one),
            "list": call("GET", messages),
            "query": call("POST", f"{self.documents}:runQuery", query),
            "delete": call("DELETE", one),
            "change": self.commit(write={"currentDocument": None}),
        }.items():
            with self.subTest(what):
                self.assertEqual(403, status)


def text(value: str) -> dict[str, str]:
    """A string as Firestore's REST interface writes it."""
    return {"stringValue": value}


if __name__ == "__main__":
    unittest.main()
