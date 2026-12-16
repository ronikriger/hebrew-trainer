#!/usr/bin/env python3
"""Build the phone web app in web/ from its sources.

- web/index.html   from web/src/app.html, with the learning engine (web/src/core.js) and the
                   starter packs (web/src/packs.js) inlined
- web/words.js     the 4,000 most common words (web/src/top4000.json), loaded by index.html
                   with a content hash, so a changed list is always fetched fresh
- web/sents.js     example sentences for the 4,000 (web/src/sents.json), loaded after the app
                   has opened, also by content hash

Run from anywhere: python3 scripts/build_web.py
"""
import hashlib
import json
import pathlib

root = pathlib.Path(__file__).resolve().parent.parent / "web"
src = (root / "src" / "app.html").read_text(encoding="utf-8")
core = (root / "src" / "core.js").read_text(encoding="utf-8").strip()
packs = (root / "src" / "packs.js").read_text(encoding="utf-8").strip()
words = json.loads((root / "src" / "top4000.json").read_text(encoding="utf-8"))
sents = json.loads((root / "src" / "sents.json").read_text(encoding="utf-8"))
for marker in ("/*PACKS*/", "<!--WORDS-->", "<!--CORE-->", "/*SENTS*/"):
    if marker not in src:
        raise SystemExit(f"app.html is missing the {marker} placeholder")
if "</script" in core:
    raise SystemExit("core.js must not contain </script")


def write_hashed(name, js):
    (root / name).write_text(js, encoding="utf-8")
    return hashlib.sha256(js.encode("utf-8")).hexdigest()[:10]


js = "// The 4,000 most common Hebrew words, most common first. Built from web/src/top4000.json.\n"
js += "// Row: [hebrew, spelling without niqqud if different, sound, meaning, notes, part of speech, examples, root]\n"
js += "const TOP=" + json.dumps(words, ensure_ascii=False, separators=(",", ":")) + ";\n"
ver = write_hashed("words.js", js)

sj = "// Example sentences for the 4,000 words (Tatoeba, CC BY 2.0 FR). Built from web/src/sents.json.\n"
sj += "// s: [hebrew, english]; t: for each sentence, the list rank of each word in it (0: not on the list);\n"
sj += "// w: list rank -> [[sentence index, the form used when it isn't the word's own spelling]].\n"
sj += "self.SENTS=" + json.dumps(sents, ensure_ascii=False, separators=(",", ":")) + ";\n"
sver = write_hashed("sents.js", sj)

html = (src.replace("<!--CORE-->", '<script id="core">\n' + core + "\n</script>", 1)
        .replace("/*PACKS*/", packs, 1)
        .replace("/*SENTS*/", f"'sents.js?v={sver}'", 1)
        .replace("<!--WORDS-->", f'<script src="words.js?v={ver}"></script>', 1))
# The version shown in Settings: when it was built and a short fingerprint of the page.
import datetime
stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%-d %b %Y %H:%M UTC")
build = hashlib.sha256(html.encode("utf-8")).hexdigest()[:7] + " · " + stamp
html = html.replace("/*BUILD*/'dev'", json.dumps(build), 1)
(root / "index.html").write_text(html, encoding="utf-8")
print("wrote", root / "index.html", "words.js", f"({len(words)} words, v={ver})", "sents.js", f"({len(sents['s'])} sentences, v={sver})")
