#!/usr/bin/env python3
"""Build the phone web app in web/ from its sources.

- web/index.html   from web/src/app.html, with the starter packs (web/src/packs.js) inlined
- web/words.js     the 4,000 most common words (web/src/top4000.json), loaded by index.html
                   with a content hash, so a changed list is always fetched fresh

Run from anywhere: python3 scripts/build_web.py
"""
import hashlib
import json
import pathlib

root = pathlib.Path(__file__).resolve().parent.parent / "web"
src = (root / "src" / "app.html").read_text(encoding="utf-8")
packs = (root / "src" / "packs.js").read_text(encoding="utf-8").strip()
words = json.loads((root / "src" / "top4000.json").read_text(encoding="utf-8"))
for marker in ("/*PACKS*/", "<!--WORDS-->"):
    if marker not in src:
        raise SystemExit(f"app.html is missing the {marker} placeholder")

js = "// The 4,000 most common Hebrew words, most common first. Built from web/src/top4000.json.\n"
js += "// Row: [hebrew, spelling without niqqud if different, sound, meaning, notes, part of speech, examples]\n"
js += "const TOP=" + json.dumps(words, ensure_ascii=False, separators=(",", ":")) + ";\n"
(root / "words.js").write_text(js, encoding="utf-8")
ver = hashlib.sha256(js.encode("utf-8")).hexdigest()[:10]

html = src.replace("/*PACKS*/", packs, 1).replace("<!--WORDS-->", f'<script src="words.js?v={ver}"></script>', 1)
(root / "index.html").write_text(html, encoding="utf-8")
print("wrote", root / "index.html", "and", root / "words.js", f"({len(words)} words, v={ver})")
