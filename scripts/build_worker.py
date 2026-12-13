#!/usr/bin/env python3
"""Build the Cloudflare Worker that serves the phone web app.

The page's files (web/) are built into one Worker script, the same way as Lifeboard: there is
no separate static-assets upload, and no database (your words stay on your phone).

    python3 scripts/build_worker.py        # writes build/worker/worker.js
    scripts/deploy_cloudflare.sh           # builds and uploads it

The address is https://hebrew-trainer.<your-subdomain>.workers.dev.
"""
import base64
import hashlib
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
WEB = ROOT / "web"
OUT = ROOT / "build" / "worker" / "worker.js"

TYPES = {
    ".html": "text/html; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".webmanifest": "application/manifest+json; charset=utf-8",
    ".png": "image/png",
    ".svg": "image/svg+xml",
    ".ico": "image/x-icon",
}
TEXT = {".html", ".js", ".webmanifest", ".svg"}
# The page and the service worker must always be checked for updates; icons can be cached.
NO_CACHE = {"/index.html", "/sw.js", "/manifest.webmanifest"}


def files():
    out = {}
    for p in sorted(WEB.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(WEB).as_posix()
        if rel.startswith("src/") or p.suffix not in TYPES:
            continue  # sources are built into index.html
        data = p.read_bytes()
        entry = {
            "type": TYPES[p.suffix],
            "etag": '"' + hashlib.sha256(data).hexdigest()[:20] + '"',
            "cache": "no-cache" if "/" + rel in NO_CACHE else "public, max-age=86400",
        }
        if p.suffix in TEXT:
            entry["text"] = data.decode("utf-8")
        else:
            entry["b64"] = base64.b64encode(data).decode("ascii")
        out["/" + rel] = entry
    return out


WORKER = r"""// Built by scripts/build_worker.py from web/. Do not edit: change web/ and rebuild.
const FILES = __FILES__;

const SECURITY = {
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'no-referrer',
  'permissions-policy': 'camera=(), geolocation=(), microphone=(self)',
};

const bodies = new Map();
function bodyOf(path, f) {
  if (!bodies.has(path)) bodies.set(path, f.text !== undefined ? f.text : Uint8Array.from(atob(f.b64), (c) => c.charCodeAt(0)));
  return bodies.get(path);
}

// If-None-Match uses the weak comparison: Cloudflare turns the ETag into W/"…" when it compresses.
function etagMatches(header, etag) {
  if (!header) return false;
  const bare = (t) => t.trim().replace(/^W\//, '');
  return header.split(',').some((t) => t.trim() === '*' || bare(t) === bare(etag));
}

export default {
  async fetch(request) {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return new Response('Method not allowed', { status: 405, headers: { allow: 'GET, HEAD' } });
    }
    let path;
    try {
      path = decodeURIComponent(new URL(request.url).pathname);
    } catch {
      return new Response('Bad address', { status: 400, headers: { 'content-type': 'text/plain; charset=utf-8' } });
    }
    if (path.endsWith('/')) path += 'index.html';
    const f = Object.hasOwn(FILES, path) ? FILES[path] : null;
    if (!f) return new Response('Not found', { status: 404, headers: { 'content-type': 'text/plain; charset=utf-8', ...SECURITY } });
    const headers = { 'content-type': f.type, etag: f.etag, 'cache-control': f.cache, ...SECURITY };
    if (etagMatches(request.headers.get('if-none-match'), f.etag)) return new Response(null, { status: 304, headers });
    if (request.method === 'HEAD') return new Response(null, { headers });
    return new Response(bodyOf(path, f), { headers });
  },
};
"""


def main():
    fs = files()
    if "/index.html" not in fs:
        raise SystemExit("web/index.html is missing: run scripts/build_web.py first")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(WORKER.replace("__FILES__", json.dumps(fs, ensure_ascii=False, indent=0)), encoding="utf-8")
    size = OUT.stat().st_size
    print(f"{OUT.relative_to(ROOT)}: {len(fs)} files, {size / 1024:.0f} KB")
    for path in fs:
        print("  " + path)


if __name__ == "__main__":
    main()
