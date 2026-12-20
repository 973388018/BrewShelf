#!/usr/bin/env python3
"""Refresh BrewShelf's directory metadata and selected vendor PNGs. Python 3.9+."""

from concurrent.futures import ThreadPoolExecutor
from datetime import date
import hashlib
import json
from pathlib import Path
import re
import time
from urllib.error import HTTPError
from urllib.request import urlopen

RESOURCES = Path(__file__).resolve().parents[1] / "Resources"
RAW = "https://raw.githubusercontent.com/alielsokary/CaskFlow"
TREE = "https://api.github.com/repos/alielsokary/CaskFlow/git/trees/icons"
ANALYTICS = "https://formulae.brew.sh/api/analytics/cask-install/30d.json"
PRIORITY = """
iina rectangle raycast localsend stats obsidian visual-studio-code iterm2 figma
blender orbstack firefox google-chrome neteasemusic wechat telegram vlc brave-browser
notion spotify obs alt-tab discord maccy keka coteditor imageoptim the-unarchiver
handbrake chatgpt github zoom docker-desktop postman hiddenbar cleanshot shottr typora
rustdesk sublime-text mpv transmission qbittorrent steam signal cursor zed wezterm
alfred keepassxc thunderbird pearcleaner appcleaner keepingyouawake monitorcontrol
scroll-reverser betterdisplay switchhosts snipaste bitwarden libreoffice calibre
wailbrew android-studio affinity-photo affinity-designer mas
""".split()
# Homebrew cask.json old_tokens. Keep a copy under the old token for older catalogs.
RENAMES = {"handbrake": "handbrake-app", "mpv": "stolendata-mpv", "cursor": "grok-build-app"}


def fetch(url):
    for attempt in range(4):
        try:
            with urlopen(url, timeout=20) as response:
                return response.read()
        except OSError as error:
            if attempt == 3 or isinstance(error, HTTPError) and error.code == 404:
                raise
            time.sleep(2 ** attempt)


def write_json(filename, data):
    (RESOURCES / filename).write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


def metadata():
    source = json.loads(fetch(f"{RAW}/master/categories.json"))
    license_text = fetch(f"{RAW}/master/LICENSE")
    data = json.loads(fetch(ANALYTICS))
    categories = {k: v["primary"] for k, v in source["tokenToCategory"].items()}
    if (len(categories) != source["totalCasks"]
            or not set(categories.values()) <= set(source["categories"])
            or b"MIT License" not in license_text):
        raise ValueError("Unexpected CaskFlow category data or license")

    items = [{"token": row["cask"], "count": int(str(row["count"]).replace(",", ""))}
             for row in data["items"][:300]]
    start, end = data["start_date"], data["end_date"]
    if (data["category"] != "cask_install" or len(items) != 300
            or date.fromisoformat(start) >= date.fromisoformat(end)
            or items != sorted(items, key=lambda item: -item["count"])):
        raise ValueError("Unexpected Homebrew analytics data")

    (RESOURCES / "CaskFlow-LICENSE.txt").write_bytes(license_text)
    write_json("Categories.json", dict(sorted(categories.items())))
    write_json("Top.json", {"start": start, "end": end, "items": items})
    print(f"CaskFlow {source['generatedDate']}: {len(categories)} casks")
    print(f"Homebrew {start} – {end}: {len(items)} casks")
    return items


def valid_png(data, blob_id):
    # Verify the unmodified upstream Git blob, including the PNG header.
    header = f"blob {len(data)}\0".encode()
    return (data.startswith(b"\x89PNG\r\n\x1a\n") and
            hashlib.sha1(header + data).hexdigest() == blob_id)


def refresh_icons(items):
    folder = RESOURCES / "Icons"
    folder.mkdir(parents=True, exist_ok=True)
    tree = json.loads(fetch(TREE))
    if tree["truncated"]:
        raise ValueError("Incomplete CaskFlow icon directory")
    icons = {e["path"][:-4]: e["sha"] for e in tree["tree"]
             if e["type"] == "blob" and re.fullmatch(r"[a-z0-9][a-z0-9@+._-]*\.png", e["path"])}
    popular = [item["token"] for item in items if item["token"] in icons][:100]
    selected = list(dict.fromkeys([*PRIORITY, *RENAMES.values(), *popular]))
    # Keep original artwork when an old token still has its own PNG.
    destinations = {}
    for token in selected:
        source = token if token in icons else RENAMES.get(token)
        if source in icons:
            destinations.setdefault(source, []).append(folder / f"{token}.png")
        else:
            print(f"No CaskFlow icon: {token}")

    def save(source):
        try:
            paths = destinations[source]
            expected = icons[source]
            data = next((p.read_bytes() for p in paths if p.is_file()), b"")
            if not valid_png(data, expected):
                data = fetch(f"{RAW}/icons/{source}.png")
                if not valid_png(data, expected):
                    raise ValueError("Unexpected PNG or outdated manifest")
            for path in paths:
                if not path.exists() or path.read_bytes() != data:
                    path.write_bytes(data)
            return len(paths)
        except (OSError, ValueError) as error:
            print(f"{source}: {error}")
            return 0

    with ThreadPoolExecutor(max_workers=6) as pool:
        counts = list(pool.map(save, destinations))
    print(f"{sum(counts)} PNGs from {sum(bool(n) for n in counts)} upstream files")
    if 0 in counts:
        raise SystemExit("Some downloads failed. Rerun to retry missing files.")


if __name__ == "__main__":
    refresh_icons(metadata())
