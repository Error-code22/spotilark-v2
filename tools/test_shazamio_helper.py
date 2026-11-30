#!/usr/bin/env python3
# Spotilark — stdlib-only unit tests for tools/shazamio_helper.py.
# Each test loads a FRESH copy of the helper with a controlled shazamio stub.

import contextlib
import importlib.util
import io
import json
import os
import sys
import unittest
from unittest.mock import MagicMock

HELPER_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "shazamio_helper.py")
SCRIPT_NAME = os.path.basename(HELPER_PATH)


def load_helper(fake_shazamio):
    """Inject fake shazamio under the literal 'shazamio' key, load a fresh helper copy."""
    sys.modules["shazamio"] = fake_shazamio
    key = f"shazamio_helper_test_{id(fake_shazamio)}"
    spec = importlib.util.spec_from_file_location(key, HELPER_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class ShazamioHelperTests(unittest.TestCase):
    def setUp(self):
        self._saved_shazamio = sys.modules.get("shazamio")
        self._saved_argv = list(sys.argv)

    def tearDown(self):
        if self._saved_shazamio is None:
            sys.modules.pop("shazamio", None)
        else:
            sys.modules["shazamio"] = self._saved_shazamio
        sys.argv = self._saved_argv

    def _run_main(self, module, argv):
        sys.argv = argv
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            try:
                module.main()
                exit_code = 0
            except SystemExit as exc:
                exit_code = int(exc.code) if exc.code is not None else 1
        lines = [ln for ln in buf.getvalue().splitlines() if ln.strip()]
        return exit_code, lines, buf.getvalue()

    def _make_fake_shazamio(self, result=None, exc=None, calls=None):
        fake = MagicMock(name="shazamio")

        class Shazam:
            def __init__(self):
                pass

            async def recognize_song(self, path):
                if calls is not None:
                    calls.append(path)
                if exc is not None:
                    raise exc
                return result

        fake.Shazam = Shazam
        return fake

    def test_missing_shazamio_imports_import_error(self):
        sys.modules["shazamio"] = None
        key = f"shazamio_helper_test_missing_{id(None)}"
        spec = importlib.util.spec_from_file_location(key, HELPER_PATH)
        module = importlib.util.module_from_spec(spec)
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            try:
                spec.loader.exec_module(module)
                exit_code = 0
            except SystemExit as exc:
                exit_code = int(exc.code) if exc.code is not None else 1
        self.assertEqual(exit_code, 0)
        lines = [ln for ln in buf.getvalue().splitlines() if ln.strip()]
        self.assertEqual(len(lines), 1)
        data = json.loads(lines[0].strip())
        # Do not pin the interpreter's ImportError wording; it differs by version.
        self.assertEqual(data["ok"], False)
        self.assertEqual(data["error"], "import")
        self.assertTrue(data["detail"])

    def test_success_track_matches_passthrough(self):
        track = {"key": "k", "title": "T", "subtitle": "S"}
        matches = [{"offset": 0}]
        calls = []
        fake = self._make_fake_shazamio(
            result={"track": track, "matches": matches}, calls=calls)
        module = load_helper(fake)
        sys.argv = [SCRIPT_NAME, "temp.wav"]
        exit_code, lines, _ = self._run_main(module, sys.argv)
        self.assertEqual(exit_code, 0)
        self.assertEqual(calls, ["temp.wav"])
        self.assertEqual(len(lines), 1)
        data = json.loads(lines[0].strip())
        self.assertTrue(data["ok"])
        self.assertEqual(data["track"], track)
        self.assertEqual(data["matches"], matches)

    def test_connection_error_network(self):
        fake = self._make_fake_shazamio(exc=ConnectionError("boom"))
        module = load_helper(fake)
        sys.argv = [SCRIPT_NAME, "temp.wav"]
        exit_code, lines, _ = self._run_main(module, sys.argv)
        self.assertEqual(exit_code, 0)
        self.assertEqual(len(lines), 1)
        data = json.loads(lines[0].strip())
        self.assertFalse(data["ok"])
        self.assertEqual(data["error"], "network")

    def test_aiohttp_exception_network(self):
        class AiohttpClientError(Exception):
            __module__ = "aiohttp.client_exceptions"
            __name__ = "ClientError"

        fake = self._make_fake_shazamio(exc=AiohttpClientError("gone"))
        module = load_helper(fake)
        sys.argv = [SCRIPT_NAME, "temp.wav"]
        exit_code, lines, _ = self._run_main(module, sys.argv)
        self.assertEqual(exit_code, 0)
        self.assertEqual(len(lines), 1)
        data = json.loads(lines[0].strip())
        self.assertFalse(data["ok"])
        self.assertEqual(data["error"], "network")

    def test_file_not_found_decode(self):
        fake = self._make_fake_shazamio(exc=FileNotFoundError("no file"))
        module = load_helper(fake)
        sys.argv = [SCRIPT_NAME, "temp.wav"]
        exit_code, lines, _ = self._run_main(module, sys.argv)
        self.assertEqual(exit_code, 0)
        self.assertEqual(len(lines), 1)
        data = json.loads(lines[0].strip())
        self.assertFalse(data["ok"])
        self.assertEqual(data["error"], "decode")

    def test_value_error_unknown(self):
        fake = self._make_fake_shazamio(exc=ValueError("bad"))
        module = load_helper(fake)
        sys.argv = [SCRIPT_NAME, "temp.wav"]
        exit_code, lines, _ = self._run_main(module, sys.argv)
        self.assertEqual(exit_code, 0)
        self.assertEqual(len(lines), 1)
        data = json.loads(lines[0].strip())
        self.assertFalse(data["ok"])
        self.assertEqual(data["error"], "unknown")

    def test_missing_argument_unknown(self):
        fake = self._make_fake_shazamio()
        module = load_helper(fake)
        sys.argv = [SCRIPT_NAME]
        exit_code, lines, _ = self._run_main(module, sys.argv)
        self.assertEqual(exit_code, 0)
        self.assertEqual(len(lines), 1)
        data = json.loads(lines[0].strip())
        self.assertFalse(data["ok"])
        self.assertEqual(data["error"], "unknown")

    def test_non_dict_result_ok_nulls(self):
        fake = self._make_fake_shazamio(result=None)
        module = load_helper(fake)
        sys.argv = [SCRIPT_NAME, "temp.wav"]
        exit_code, lines, _ = self._run_main(module, sys.argv)
        self.assertEqual(exit_code, 0)
        self.assertEqual(len(lines), 1)
        data = json.loads(lines[0].strip())
        self.assertTrue(data["ok"])
        self.assertIsNone(data["track"])
        self.assertIsNone(data["matches"])


if __name__ == "__main__":
    unittest.main()
