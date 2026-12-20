#!/usr/bin/env python3
"""Build a portable UTF-8 ZIP from the app or the source staging directory."""
from pathlib import Path
from sys import argv
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(argv[1])
with ZipFile(argv[2], "w", compression=ZIP_DEFLATED, compresslevel=9) as archive:
    for entry in sorted(root.rglob("*")):
        path = entry.relative_to(root.parent)
        if any(part in {".DS_Store", "__pycache__", "__MACOSX", ".git"} or
               part.startswith("._") or part.endswith(".pyc") for part in path.parts):
            continue
        if entry.is_symlink():
            raise ValueError(f"Unexpected symlink: {path}")
        if entry.is_file():
            archive.write(entry, path)
