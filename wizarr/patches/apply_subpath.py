#!/usr/bin/env python3
"""Apply Krate subpath support to a Wizarr tree.

Caddy forwards the public path and sets X-Forwarded-Prefix. This patch strips
that prefix for Flask, trusts proxy headers, and prefixes absolute browser URLs.
Idempotent on current main and release trees.
"""
from __future__ import annotations

import sys
from pathlib import Path

MIDDLEWARE = '''"""Krate reverse-proxy helpers (X-Forwarded-Prefix + ProxyFix)."""


class ForwardedPrefixMiddleware:
    """Strip Krate subpath from PATH_INFO; Caddy sends the full public path upstream."""

    def __init__(self, app):
        self.app = app

    def __call__(self, environ, start_response):
        prefix = (environ.get("HTTP_X_FORWARDED_PREFIX") or "").rstrip("/")
        if prefix:
            path = environ.get("PATH_INFO") or ""
            if path == prefix or path.startswith(prefix + "/"):
                environ["SCRIPT_NAME"] = prefix
                rest = path[len(prefix) :] or "/"
                environ["PATH_INFO"] = rest
        return self.app(environ, start_response)
'''

CONTEXT_FN = '''

def inject_krate_url_base():
    """Krate subpath prefix for templates and client-side URL helpers."""
    from flask import has_request_context, request

    base = ""
    if has_request_context():
        base = (request.script_root or "").rstrip("/")
    return {"krate_url_base": base}
'''

HEAD_JS = '''    <script>
      window.WIZARR_URL_BASE = {{ krate_url_base|default("")|tojson }};
      function wizarrUrl(p) {
        if (typeof p !== "string") return p;
        if (!p.startsWith("/")) return p;
        const b = window.WIZARR_URL_BASE || "";
        if (!b || p.startsWith(b + "/") || p === b) return p;
        return b + p;
      }
      window.wizarrUrl = wizarrUrl;
    </script>
'''

BODY_JS = '''    <script>
      document.body.addEventListener("htmx:configRequest", function (evt) {
        if (evt.detail.path) evt.detail.path = wizarrUrl(evt.detail.path);
      });
      document.addEventListener("DOMContentLoaded", function () {
        document.querySelectorAll('form[action^="/"]').forEach(function (form) {
          const action = form.getAttribute("action");
          if (action && action.charAt(0) === "/") form.action = wizarrUrl(action);
        });
      });
      (function () {
        const _fetch = window.fetch;
        window.fetch = function (input, init) {
          if (typeof input === "string") input = wizarrUrl(input);
          else if (input instanceof Request) {
            const url = wizarrUrl(input.url);
            if (url !== input.url) input = new Request(url, input);
          }
          return _fetch.call(this, input, init);
        };
      })();
    </script>
'''


def _read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def _write(path: Path, text: str) -> None:
    path.write_text(text, encoding="utf-8")


def patch_init(root: Path) -> None:
    path = root / "app" / "__init__.py"
    text = _read(path)
    if "from .krate_middleware import ForwardedPrefixMiddleware" not in text:
        needle = "from flask import Flask\n"
        if needle not in text:
            raise SystemExit("wizarr: app/__init__.py is missing Flask import")
        text = text.replace(
            needle,
            needle + "from .krate_middleware import ForwardedPrefixMiddleware\n",
            1,
        )
    if "inject_krate_url_base" not in text:
        old = "        inject_server_name,\n    )"
        new = "        inject_server_name,\n        inject_krate_url_base,\n    )"
        if old not in text:
            raise SystemExit("wizarr: app/__init__.py context processor import block changed")
        text = text.replace(old, new, 1)
        old = "    app.context_processor(inject_html_locale)\n"
        new = (
            "    app.context_processor(inject_html_locale)\n"
            "    app.context_processor(inject_krate_url_base)\n"
        )
        if old not in text:
            raise SystemExit("wizarr: app/__init__.py context processor registration changed")
        text = text.replace(old, new, 1)
    if "ForwardedPrefixMiddleware(app.wsgi_app)" not in text:
        needle = "\n    return app\n"
        if not text.endswith(needle) and not text.rstrip().endswith("    return app"):
            raise SystemExit("wizarr: app/__init__.py no longer ends with return app")
        text = text.rstrip()
        if not text.endswith("    return app"):
            raise SystemExit("wizarr: app/__init__.py return app indent changed")
        text = text[: -len("    return app")] + (
            "    app.wsgi_app = ForwardedPrefixMiddleware(app.wsgi_app)\n\n"
            "    return app\n"
        )
    _write(path, text)


def patch_context(root: Path) -> None:
    path = root / "app" / "context_processors.py"
    text = _read(path)
    if "def inject_krate_url_base(" not in text:
        _write(path, text.rstrip() + CONTEXT_FN)
    else:
        _write(path, text)


def patch_redirects(root: Path) -> None:
    auth = root / "app" / "blueprints" / "auth" / "routes.py"
    text = _read(auth)
    text = text.replace('return redirect("/")', 'return redirect(url_for("public.root"))')
    _write(auth, text)

    public = root / "app" / "blueprints" / "public" / "routes.py"
    text = _read(public)
    text = text.replace('return redirect("/setup/")', 'return redirect(url_for("setup.onboarding"))')
    text = text.replace('return redirect("/admin")', 'return redirect(url_for("admin.dashboard"))')
    _write(public, text)


def patch_base(root: Path) -> None:
    path = root / "app" / "templates" / "base.html"
    text = _read(path)
    if "window.WIZARR_URL_BASE" not in text:
        needle = '    <meta name="csrf-token" content="{{ csrf_token() }}">\n'
        if needle not in text:
            raise SystemExit("wizarr: base.html csrf meta tag changed")
        text = text.replace(needle, needle + HEAD_JS, 1)
    if "htmx:configRequest" not in text:
        needle = "  </body>\n</html>"
        if needle not in text:
            raise SystemExit("wizarr: base.html closing body tag changed")
        text = text.replace(needle, BODY_JS + needle, 1)
    _write(path, text)


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: apply_subpath.py <wizarr-root>", file=sys.stderr)
        return 2
    root = Path(sys.argv[1])
    _write(root / "app" / "krate_middleware.py", MIDDLEWARE)
    patch_init(root)
    patch_context(root)
    patch_redirects(root)
    patch_base(root)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
