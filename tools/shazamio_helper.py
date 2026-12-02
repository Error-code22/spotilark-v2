#!/usr/bin/env python3
# Spotilark - host-side helper for the M11 "Identify" feature.
#
# Usage: python tools/shazamio_helper.py <temp.wav>
#
# Prints exactly one JSON line on stdout; the Dart side reads the JSON, not the
# exit code (we always exit 0):
#   {"ok":true,"track":{"key","title","subtitle","images":{...}},"matches":[...],
#    "youtube":{"videoId":"...","caption":"..."}}
#   {"ok":false,"error":"import"|"decode"|"network"|"unknown","detail":"..."}
#
# `youtube` is the video Shazam's own player uses for the track, when Shazam
# has one. It is a normal YouTube video id, so yt-dlp can play it directly.
#
# shazamio is imported from the user's own Python environment at runtime. It is
# never bundled with, or declared as a dependency of, this repository.
#
# This file is part of Spotilark, licensed under the GNU General Public License
# v3 or later: https://www.gnu.org/licenses/gpl-3.0.html
import asyncio
import json
import re
import sys
from urllib.parse import parse_qs, quote_plus, urlparse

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


_VIDEO_ID = re.compile(r"^[A-Za-z0-9_-]{6,}$")


def _youtube_id(uri):
    """Extract the video id from a youtu.be / youtube.com URL."""
    try:
        parsed = urlparse(uri)
    except Exception:
        return None
    host = (parsed.hostname or "").lower()
    video_id = ""
    if host in ("youtu.be", "www.youtu.be"):
        parts = [p for p in parsed.path.split("/") if p]
        video_id = parts[0] if parts else ""
    elif host.endswith("youtube.com") or host.endswith("youtube-nocookie.com"):
        if parsed.path.startswith("/watch"):
            video_id = (parse_qs(parsed.query).get("v") or [""])[0]
        else:
            parts = [p for p in parsed.path.split("/") if p]
            if len(parts) >= 2 and parts[0] in ("embed", "shorts", "v", "live"):
                video_id = parts[1]
    return video_id if _VIDEO_ID.match(video_id) else None


async def _youtube_video(shazam, track):
    """The YouTube video Shazam shows for [track], or None.

    Shazam answers this endpoint with `null` when it has no music video for
    the track, which is what keeps obscure songs from playing a random result.
    Every failure is swallowed: recognition must still succeed without it.
    """
    get_data = getattr(shazam, "get_youtube_data", None)
    key = track.get("key")
    title = track.get("title")
    if get_data is None or not key or not title:
        return None
    query = quote_plus(f'{track.get("subtitle") or ""} "{title}"')
    link = (f"https://cdn.shazam.com/video/v3/-/GB/iphone/{key}"
            f"/youtube/video?q={query}")
    try:
        data = await get_data(link)
    except Exception:
        return None
    if not isinstance(data, dict):
        return None
    for action in data.get("actions") or []:
        if isinstance(action, dict):
            video_id = _youtube_id(action.get("uri") or "")
            if video_id:
                return {"videoId": video_id, "caption": data.get("caption")}
    return None


async def _run(path):
    shazam = shazamio.Shazam()
    try:
        # shazamio 0.9 renamed recognize_song() to recognize() and accepts a
        # path. Keep working with older installs that only have recognize_song().
        recognize = getattr(shazam, "recognize_song", None) or shazam.recognize
        result = await recognize(path)
        youtube = None
        if isinstance(result, dict) and isinstance(result.get("track"), dict):
            youtube = await _youtube_video(shazam, result["track"])
        return result, youtube
    finally:
        # Older shazamio builds may not expose close(); a leftover session only
        # prints a warning on stderr and must never fail recognition.
        close = getattr(shazam, "close", None)
        if close is not None:
            try:
                await close()
            except Exception:
                pass


def main():
    if len(sys.argv) < 2:
        fail("unknown", "missing audio path")
    path = sys.argv[1]
    try:
        result, youtube = asyncio.run(_run(path))
    except Exception as exc:  # classify; never crash the Dart side
        fail(classify(exc), f"{type(exc).__name__}: {exc}")
    track = result.get("track") if isinstance(result, dict) else None
    matches = result.get("matches") if isinstance(result, dict) else None
    print(json.dumps({"ok": True, "track": track, "matches": matches,
                      "youtube": youtube}, default=str))


if __name__ == "__main__":
    main()
