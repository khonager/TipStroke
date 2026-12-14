#!/usr/bin/env python3
"""Prepare offline icon entries for the next TipStroke build."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct

ROOT = Path(__file__).resolve().parents[1] / "flutter_lab/assets/icons"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    add = commands.add_parser("add", help="Stage one exported PNG as a contender")
    add.add_argument("png", type=Path)
    for field in ("name", "credit", "update"):
        add.add_argument("--" + field, required=True)
    select = commands.add_parser("choose", help="Choose the release default")
    select.add_argument("icon")
    select.add_argument("file", help="Catalog filename or original")
    commands.add_parser("reopen", help="Remove a final choice").add_argument("icon")
    commands.add_parser("list", help="Show entries and current choices")
    args = parser.parse_args()
    path = ROOT / "catalog.json"
    catalog = json.loads(path.read_text(encoding="utf-8"))
    entries, final = catalog["entries"], catalog["final"]
    if args.action == "list":
        for entry in entries:
            print(entry["icon"], entry["file"], entry["name"], entry["credit"], entry["update"])
        print("Final choices", final)
        return
    if args.action == "add":
        match = re.fullmatch(r"tipstroke-[0-9]+-([a-zA-Z0-9-]+)\.png", args.png.name)
        if not match:
            parser.error("Use a PNG with its original TipStroke export name.")
        if args.png.stat().st_size > 512 * 1024:
            parser.error("PNG is too large.")
        data = args.png.read_bytes()
        header = b"\x89PNG\r\n\x1a\n" + struct.pack(">I4sIIBB", 13, b"IHDR", 240, 240, 8, 6)
        if not data.startswith(header):
            parser.error("Expected a 240 × 240 RGBA PNG.")
        icon = match.group(1)
        filename = f"{icon}-{hashlib.sha256(data).hexdigest()[:12]}.png"
        if any(e["file"] == filename for e in entries):
            parser.error("This design is already in the catalog.")
        fields = {k: getattr(args, k).strip() for k in ("name", "credit", "update")}
        if not all(fields.values()):
            parser.error("Give the entry a name, public credit and update label.")
        (ROOT / filename).write_bytes(data)
        entries.insert(0, {"icon": icon, "file": filename, **fields})
        print("Added", icon, filename)
    elif args.action == "choose":
        if args.file != "original" and not any(
            e["file"] == args.file and e["icon"] == args.icon for e in entries
        ):
            parser.error("No such contender for this icon.")
        final[args.icon] = args.file
    elif args.action == "reopen":
        final.pop(args.icon, None)
    staging = path.with_suffix(".tmp")
    staging.write_text(json.dumps(catalog, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    staging.replace(path)


if __name__ == "__main__":
    main()
