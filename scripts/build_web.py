#!/usr/bin/env python3
"""Build web/index.html from web/src/app.html and web/src/packs.js.

The starter word packs live in packs.js so the app source stays readable.
Run from anywhere: python3 scripts/build_web.py
"""
import pathlib

root = pathlib.Path(__file__).resolve().parent.parent / "web"
src = (root / "src" / "app.html").read_text(encoding="utf-8")
packs = (root / "src" / "packs.js").read_text(encoding="utf-8").strip()
if "/*PACKS*/" not in src:
    raise SystemExit("app.html is missing the /*PACKS*/ placeholder")
(root / "index.html").write_text(src.replace("/*PACKS*/", packs, 1), encoding="utf-8")
print("wrote", root / "index.html")
