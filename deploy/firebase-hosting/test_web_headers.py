"""Tests for web_headers.py (#707, architecture.md D65). Standard library
only; run by check.sh:

    python3 -m unittest discover -s deploy/firebase-hosting
"""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import web_headers as wh

BASE = {"KETOCLUB_BACKEND_URL": "https://api.ketoclub.example"}
FIREBASE = {
    **BASE,
    "KETOCLUB_FIREBASE_API_KEY": "key",
    "KETOCLUB_FIREBASE_APP_ID": "1:1:web:1",
    "KETOCLUB_FIREBASE_SENDER_ID": "1",
    "KETOCLUB_FIREBASE_PROJECT_ID": "ketoclub-prod",
}


def directives(policy: str) -> dict[str, list[str]]:
    out: dict[str, list[str]] = {}
    for part in policy.split(";"):
        name, *sources = part.split()
        out[name] = sources
    return out


# firebase_core_web's loader, as its 4.2.0 writes it (both spellings).
CORE_SOURCE = """
        final trustedScript = policy.createScript('''
            window.ff_trigger_$windowVar = async (callback) => {
              console.debug("Initializing Firebase $windowVar");
              callback(await import("$stringUrl"));
            };
          ''', null);
    } else {
      final stringUrl = src;
      script.text =
          '''
      window.ff_trigger_$windowVar = async (callback) => {
        console.debug("Initializing Firebase $windowVar");
        callback(await import("$stringUrl"));
      };
    ''';
"""
VERSION_SOURCE = "const String supportedFirebaseJsSdkVersion = '13.3.0';\n"


def fake_packages(root: Path, packages: dict[str, str]) -> Path:
    """A package_config.json naming ``packages`` (name: core source)."""
    entries = []
    for name, source in packages.items():
        lib = root / name / "lib" / "src"
        lib.mkdir(parents=True)
        (lib / "firebase_core_web.dart").write_text(source, encoding="utf-8")
        (lib / "firebase_sdk_version.dart").write_text(VERSION_SOURCE, encoding="utf-8")
        entries.append({"name": name, "rootUri": (root / name).as_uri()})
    config = root / ".dart_tool" / "package_config.json"
    config.parent.mkdir()
    config.write_text(json.dumps({"packages": entries}), encoding="utf-8")
    return config


class OriginTest(unittest.TestCase):
    def test_keeps_scheme_host_and_port_only(self) -> None:
        self.assertEqual(
            wh.origin("https://api.example.com:8443/v1?x=1", what="x"),
            "https://api.example.com:8443",
        )
        self.assertEqual(
            wh.origin("https://tile.openstreetmap.org/{z}/{x}/{y}.png", what="x"),
            "https://tile.openstreetmap.org",
        )

    def test_a_subdomain_placeholder_is_a_wildcard(self) -> None:
        self.assertEqual(
            wh.origin("https://{s}.tile.example.org/{z}/{x}/{y}.png", what="x"),
            "https://*.tile.example.org",
        )

    def test_http_only_for_a_loopback_host(self) -> None:
        self.assertEqual(
            wh.origin("http://127.0.0.1:8000", what="x"), "http://127.0.0.1:8000"
        )
        self.assertEqual(
            wh.origin("http://localhost:8000", what="x"), "http://localhost:8000"
        )
        with self.assertRaises(wh.ConfigError):
            wh.origin("http://api.example.com", what="x")

    def test_refuses_what_a_policy_cannot_name(self) -> None:
        for url in (
            "ftp://example.com",
            "https://user:pass@example.com",
            "not a url",
            "https://exa mple.com",
            "https://example.com;script-src *",
        ):
            with self.subTest(url=url), self.assertRaises(wh.ConfigError):
                wh.origin(url, what="x")


class PolicyTest(unittest.TestCase):
    def test_needs_a_backend(self) -> None:
        with self.assertRaises(wh.ConfigError):
            wh.policy({}, [])

    def test_without_firebase_no_inline_script_and_no_google(self) -> None:
        policy = wh.policy(BASE, [])
        d = directives(policy)
        self.assertEqual(d["script-src"], ["'self'", "'wasm-unsafe-eval'"])
        self.assertEqual(
            d["connect-src"],
            [
                "'self'",
                "https://api.ketoclub.example",
                "https://tile.openstreetmap.org",
                "https://photon.komoot.io",
                "https://fonts.gstatic.com",
                "blob:",
            ],
        )
        self.assertEqual(d["frame-src"], ["'none'"])
        self.assertEqual(d["frame-ancestors"], ["'none'"])
        self.assertEqual(d["object-src"], ["'none'"])
        self.assertNotIn("google", policy)
        self.assertNotIn("'unsafe-eval'", policy)
        self.assertNotIn("'unsafe-inline'", " ".join(d["script-src"]))

    def test_styles_alone_may_be_inline(self) -> None:
        d = directives(wh.policy(BASE, []))
        self.assertEqual(d["style-src"], ["'self'", "'unsafe-inline'"])

    def test_names_the_build_tile_server(self) -> None:
        env = {
            **BASE,
            "KETOCLUB_MAP_TILE_URL": "https://tiles.example.net/{z}/{x}/{y}.png",
        }
        connect = directives(wh.policy(env, []))["connect-src"]
        self.assertIn("https://tiles.example.net", connect)
        self.assertNotIn("https://tile.openstreetmap.org", connect)

    def test_names_the_tile_servers_the_backend_may_switch_to(self) -> None:
        env = {
            **BASE,
            "KETOCLUB_MAP_TILE_ALT_URLS": (
                "https://tiles.example.net/{z}/{x}/{y}.png, "
                "https://{s}.maps.example.org/{z}/{x}/{y}.png"
            ),
        }
        connect = directives(wh.policy(env, []))["connect-src"]
        self.assertIn("https://tile.openstreetmap.org", connect)
        self.assertIn("https://tiles.example.net", connect)
        self.assertIn("https://*.maps.example.org", connect)

    def test_an_alternative_tile_server_must_be_https(self) -> None:
        env = {**BASE, "KETOCLUB_MAP_TILE_ALT_URLS": "http://tiles.example.net/{z}"}
        with self.assertRaises(wh.ConfigError):
            wh.policy(env, [])

    def test_the_contact_form_may_write_to_its_own_project_only(self) -> None:
        inbox = "https://firestore.googleapis.com/v1/projects/example-web/databases"
        env = {**BASE, "KETOCLUB_CONTACT_URL": f"{inbox}/(default)/documents"}
        connect = directives(wh.policy(env, []))["connect-src"]
        google = [source for source in connect if "googleapis" in source]
        self.assertEqual(
            ["https://firestore.googleapis.com/v1/projects/example-web/"], google
        )

    def test_a_contact_address_that_is_none_stops_the_build(self) -> None:
        for url in (
            "https://firestore.googleapis.com",
            "https://firestore.googleapis.com/v1/projects/a;b/databases/x/documents",
            "http://form.example/v1/projects/a/databases/(default)/documents",
        ):
            with self.subTest(url), self.assertRaises(wh.ConfigError):
                wh.policy({**BASE, "KETOCLUB_CONTACT_URL": url}, [])

    def test_firebase_adds_its_sdk_hashes_and_auth_frame(self) -> None:
        d = directives(wh.policy(FIREBASE, ["'sha256-AAA='"]))
        self.assertIn("https://www.gstatic.com/firebasejs/", d["script-src"])
        self.assertIn("https://apis.google.com", d["script-src"])
        self.assertIn("'sha256-AAA='", d["script-src"])
        self.assertIn("https://identitytoolkit.googleapis.com", d["connect-src"])
        self.assertEqual(d["frame-src"], ["https://ketoclub-prod.firebaseapp.com"])
        self.assertNotIn("https://www.google.com/recaptcha/", d["script-src"])

    def test_a_named_auth_domain(self) -> None:
        env = {**FIREBASE, "KETOCLUB_FIREBASE_AUTH_DOMAIN": "login.ketoclub.example"}
        self.assertEqual(
            directives(wh.policy(env, []))["frame-src"],
            ["https://login.ketoclub.example"],
        )

    def test_three_of_four_firebase_values_is_no_firebase(self) -> None:
        env = {**FIREBASE, "KETOCLUB_FIREBASE_SENDER_ID": " "}
        self.assertNotIn("google", wh.policy(env, ["'sha256-AAA='"]))

    def test_app_check_adds_recaptcha(self) -> None:
        env = {**FIREBASE, "KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY": "site"}
        d = directives(wh.policy(env, []))
        self.assertIn("https://www.google.com/recaptcha/", d["script-src"])
        self.assertIn("https://www.gstatic.com/recaptcha/", d["script-src"])
        self.assertIn("https://recaptcha.google.com/recaptcha/", d["frame-src"])
        self.assertIn(
            "https://content-firebaseappcheck.googleapis.com", d["connect-src"]
        )

    def test_app_check_without_firebase_adds_nothing(self) -> None:
        env = {**BASE, "KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY": "site"}
        self.assertNotIn("recaptcha", wh.policy(env, []))

    def test_never_allows_google_identity_services(self) -> None:
        env = {**FIREBASE, "KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY": "site"}
        self.assertNotIn("accounts.google.com", wh.policy(env, []))


class HeadersFileTest(unittest.TestCase):
    def test_one_rule_for_every_path(self) -> None:
        hosting = json.loads(wh.config_file(BASE, []))["hosting"]
        [rule] = hosting["headers"]
        self.assertEqual(rule["source"], "**")
        self.assertEqual(
            [header["key"] for header in rule["headers"]],
            [
                "Content-Security-Policy",
                "Strict-Transport-Security",
                "X-Content-Type-Options",
                "X-Frame-Options",
                "Referrer-Policy",
                "Permissions-Policy",
                "Cross-Origin-Opener-Policy",
                "Cache-Control",
            ],
        )

    def test_an_unknown_path_is_the_apps_own(self) -> None:
        # The app uses path URLs (/menu/...).
        hosting = json.loads(wh.config_file(BASE, []))["hosting"]
        self.assertEqual(hosting["public"], "web")
        self.assertEqual(
            hosting["rewrites"], [{"source": "**", "destination": "/index.html"}]
        )

    def test_no_file_outlives_its_build(self) -> None:
        self.assertIn("must-revalidate", wh.headers(BASE, [])["Cache-Control"])

    def test_the_page_may_still_ask_for_a_position(self) -> None:
        # The map's "my location" runs in the browser too.
        value = wh.headers(BASE, [])["Permissions-Policy"]
        self.assertIn("geolocation=(self)", value)
        self.assertIn("camera=()", value)

    def test_referrer_kept_for_the_tile_server(self) -> None:
        self.assertEqual(
            wh.headers(BASE, [])["Referrer-Policy"],
            "strict-origin-when-cross-origin",
        )

    def test_report_only_when_asked(self) -> None:
        sent = wh.headers({**BASE, "KETOCLUB_CSP_REPORT_ONLY": "true"}, [])
        self.assertIn("Content-Security-Policy-Report-Only", sent)
        self.assertNotIn("Content-Security-Policy", sent)


class FlutterFireHashesTest(unittest.TestCase):
    def test_hashes_both_spellings_for_each_plugin_present(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            config = fake_packages(
                Path(tmp), {"firebase_core_web": CORE_SOURCE, "firebase_auth_web": ""}
            )
            hashes = wh.flutterfire_hashes(config)
        self.assertEqual(len(hashes), 4)  # core and auth, two spellings each
        self.assertEqual(len(set(hashes)), 4)
        for value in hashes:
            self.assertRegex(value, r"^'sha256-[A-Za-z0-9+/]+=*'$")

    def test_the_hash_is_of_the_text_the_browser_runs(self) -> None:
        # The policy holding this hash let Chrome run firebase_core's
        # Trusted Types loader (firebase_core_web 4.2.0, SDK 13.3.0) on
        # 2026-12-16, with no violation (docs/DEPLOY_WEB.md, "Checked").
        with tempfile.TemporaryDirectory() as tmp:
            config = fake_packages(Path(tmp), {"firebase_core_web": CORE_SOURCE})
            hashes = wh.flutterfire_hashes(config)
        self.assertEqual(
            hashes[0], "'sha256-k9B74s4HHrP7qsWLxbghlSaym+z4iZhIgo+kxF4g9d4='"
        )
        self.assertEqual(
            hashes[0],
            wh._csp_hash(
                "            window.ff_trigger_firebase_core = async (callback) => {\n"
                '              console.debug("Initializing Firebase firebase_core");\n'
                '              callback(await import("https://www.gstatic.com/firebasejs/'
                '13.3.0/firebase-app.js"));\n'
                "            };\n"
                "          "
            ),
        )

    def test_a_changed_loader_stops_the_build(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            config = fake_packages(Path(tmp), {"firebase_core_web": "void main() {}\n"})
            with self.assertRaises(wh.ConfigError):
                wh.flutterfire_hashes(config)

    def test_no_package_config_stops_the_build(self) -> None:
        with self.assertRaises(wh.ConfigError):
            wh.flutterfire_hashes(Path("/nonexistent/package_config.json"))


class CanvasKitTest(unittest.TestCase):
    """KETOCLUB_CANVASKIT_CDN: Google's address serves CanvasKit."""

    REVISION = "0123456789abcdef0123456789abcdef01234567"
    FOLDER = f"https://www.gstatic.com/flutter-canvaskit/{REVISION}/"

    def bootstrap(self, text: str) -> Path:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "flutter_bootstrap.js"
        path.write_text(text, encoding="utf-8")
        return path

    def test_the_policy_allows_this_builds_folder_and_no_more(self) -> None:
        source = wh.canvaskit_source(
            self.bootstrap(
                f'E("{wh.CANVASKIT_CDN}",r);b={{"engineRevision":"{self.REVISION}"}}'
            )
        )
        self.assertEqual(self.FOLDER, source)
        d = directives(wh.policy(BASE, [], source))
        for name in ("script-src", "connect-src"):
            with self.subTest(name):
                google = [s for s in d[name] if "www.gstatic.com" in s]
                self.assertEqual([self.FOLDER], google)

    def test_a_build_that_serves_its_own_stops(self) -> None:
        for text in (
            "",
            f'"{wh.CANVASKIT_CDN}" {{"engineRevision":"{self.REVISION}",'
            '"useLocalCanvasKit":true}',
            f'"{wh.CANVASKIT_CDN}" {{"engineRevision":"main"}}',
            f'{{"engineRevision":"{self.REVISION}"}}',
        ):
            with self.subTest(text), self.assertRaises(wh.ConfigError):
                wh.canvaskit_source(self.bootstrap(text))
        with self.assertRaises(wh.ConfigError):
            wh.canvaskit_source(Path("/nonexistent/flutter_bootstrap.js"))


class MainTest(unittest.TestCase):
    def test_writes_the_file_and_fails_without_a_backend(self) -> None:
        import os
        from unittest import mock

        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "firebase.json"
            with mock.patch.dict(os.environ, BASE, clear=True):
                self.assertEqual(wh.main(["--out", str(out)]), 0)
            text = out.read_bytes()
            self.assertNotIn(b"\r\n", text)
            self.assertIn(b'"Content-Security-Policy"', text)
            self.assertIn("hosting", json.loads(text))
            with mock.patch.dict(os.environ, {}, clear=True):
                self.assertEqual(wh.main(["--out", str(out)]), 1)


if __name__ == "__main__":
    unittest.main()
