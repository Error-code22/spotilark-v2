#!/usr/bin/env python3
# Spotilark — host-side helper for the M11 "Identify" feature.
#
# Usage: python tools/shazamio_helper.py <temp.wav>
#
# Prints exactly one JSON line on stdout; the Dart side reads the JSON, not the
# exit code (we always exit 0):
#   {"ok":true,"track":{"key","title","subtitle","images":{...}},"matches":[...]}
#   {"ok":false,"error":"import"|"decode"|"network"|"unknown","detail":"..."}
#
# shazamio is imported from the user's own Python environment at runtime. It is
# never bundled with, or declared as a dependency of, this repository.
#
# This file is part of Spotilark, licensed under the GNU General Public License
# v3 or later: https://www.gnu.org/licenses/gpl-3.0.html
import asyncio
import json
import sys

try:
    import shazamio
except ImportError as exc:
    print(json.dumps({"ok": False, "error": "import", "detail": str(exc)}))
    sys.exit(0)


def fail(error, detail):
    print(json.dumps({"ok": False, "error": error, "detail": str(detail)},
                     default=str))
    sys.exit(0)


def classify(exc):
    module = type(exc).__module__ or ""
    name = type(exc).__name__
    if isinstance(exc, (ConnectionError, TimeoutError, asyncio.TimeoutError)) \
            or "aiohttp" in module:
        return "network"
    if isinstance(exc, (FileNotFoundError, IsADirectoryError, PermissionError)) \
            or module in ("wave", "audioop", "aifc", "sunau") \
            or name == "CalledProcessError":  # ffmpeg via pydub
        return "decode"
    return "unknown"


def main():
    if len(sys.argv) < 2:
        fail("unknown", "missing audio path")
    path = sys.argv[1]
    try:
        shazam = shazamio.Shazam()
        # shazamio 0.9 renamed recognize_song() to recognize() and accepts a
        # path. Keep working with older installs that only have recognize_song().
        recognize = getattr(shazam, "recognize_song", None) or shazam.recognize
        result = asyncio.run(recognize(path))
    except Exception as exc:  # classify; never crash the Dart side
        fail(classify(exc), f"{type(exc).__name__}: {exc}")
    track = result.get("track") if isinstance(result, dict) else None
    matches = result.get("matches") if isinstance(result, dict) else None
    print(json.dumps({"ok": True, "track": track, "matches": matches},
                     default=str))


if __name__ == "__main__":
    main()
