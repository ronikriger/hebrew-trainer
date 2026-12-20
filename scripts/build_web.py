#!/usr/bin/env python3
"""Build the phone web app in web/ from its sources.

- web/index.html   from web/src/app.html, with the learning engine (web/src/core.js) and the
                   starter packs (web/src/packs.js) inlined
- web/words.js     the 4,000 most common words (web/src/top4000.json) without their example sentences,
                   loaded by index.html with a content hash, so a changed list is always fetched fresh
- web/examples.js  those example sentences (60% of the list's size), loaded just after the first screen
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
for marker in ("/*PACKS*/", "<!--WORDS-->", "<!--CORE-->", "/*SENTS*/", "/*EXAMPLES*/"):
    if marker not in src:
        raise SystemExit(f"app.html is missing the {marker} placeholder")
if "</script" in core:
    raise SystemExit("core.js must not contain </script")


def write_hashed(name, js):
    (root / name).write_text(js, encoding="utf-8")
    return hashlib.sha256(js.encode("utf-8")).hexdigest()[:10]


# Each file has its own content hash, so a deploy that changes only the app re-downloads none of them.
# Rows keep their shape; the examples column (index 6) is 0 here and filled from examples.js.
core_rows = [r[:6] + ([0] + r[7:] if len(r) > 6 else []) for r in words]
ex_rows = [r[6] if len(r) > 6 and r[6] else 0 for r in words]
js = "// The 4,000 most common Hebrew words, most common first. Built from web/src/top4000.json.\n"
js += "// Row: [hebrew, spelling without niqqud if different, sound, meaning, notes, part of speech, 0, root]\n"
js += "// (the examples, column 6, are in examples.js)\n"
js += "const TOP=" + json.dumps(core_rows, ensure_ascii=False, separators=(",", ":")) + ";\n"
ver = write_hashed("words.js", js)

xj = "// Example sentences for the 4,000 words, by position in words.js (0: none). Built from web/src/top4000.json.\n"
xj += "self.EXS=" + json.dumps(ex_rows, ensure_ascii=False, separators=(",", ":")) + ";\n"
xver = write_hashed("examples.js", xj)

sj = "// Example sentences for the 4,000 words (Tatoeba, CC BY 2.0 FR). Built from web/src/sents.json.\n"
sj += "// s: [hebrew, english]; t: for each sentence, the list rank of each word in it (0: not on the list);\n"
sj += "// w: list rank -> [[sentence index, the form used when it isn't the word's own spelling]].\n"
sj += "self.SENTS=" + json.dumps(sents, ensure_ascii=False, separators=(",", ":")) + ";\n"
sver = write_hashed("sents.js", sj)

html = (src.replace("<!--CORE-->", '<script id="core">\n' + core + "\n</script>", 1)
        .replace("/*PACKS*/", packs, 1)
        .replace("/*SENTS*/", f"'sents.js?v={sver}'", 1)
        .replace("/*EXAMPLES*/", f"'examples.js?v={xver}'", 1)
        .replace("<!--WORDS-->", f'<script src="words.js?v={ver}"></script>', 1))
# The version shown in Settings: the git commit it was built from and when. GitHub Actions passes the commit
# being published (GITHUB_SHA); a local build uses the checked-out commit.
import datetime, os, subprocess
stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%-d %b %Y %H:%M UTC")
commit = os.environ.get("GITHUB_SHA", "")
if not commit:
    try:
        commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=root, capture_output=True, text=True).stdout.strip()
    except OSError:
        commit = ""
build = (commit[:7] or "local") + " · " + stamp
html = html.replace("/*BUILD*/'dev'", json.dumps(build), 1)
# The fonts (web/fonts) get a content hash too, so the offline helper can keep them until they change.
import re
def font_url(m):
    data = (root / "fonts" / m.group(1)).read_bytes()
    return f"url(fonts/{m.group(1)}?v={hashlib.sha256(data).hexdigest()[:10]})"
html, nfonts = re.subn(r"url\(fonts/([\w.-]+\.woff2)\)", font_url, html)
if nfonts != 4:
    raise SystemExit(f"expected 4 font files in app.html, found {nfonts}")
(root / "index.html").write_text(html, encoding="utf-8")
print("wrote", root / "index.html", "words.js", f"({len(words)} words, v={ver})", f"examples.js (v={xver})", "sents.js", f"({len(sents['s'])} sentences, v={sver})")
