#!/usr/bin/env python3
"""Prefix Episeerr inline fetch/static URLs with the Krate subpath."""
import sys

base, path = sys.argv[1], sys.argv[2]
with open(path, encoding="utf-8") as handle:
    text = handle.read()
snippet = f"""    <link rel="icon" href="{base}/static/logo.png">
    <script>
    window.EPISEERR_URL_BASE = {base!r};
    (function (b) {{
      function episeerrUrl(p) {{
        if (typeof p !== "string" || p.charAt(0) !== "/") return p;
        if (b && p.indexOf(b + "/") === 0) return p;
        return (b || "") + p;
      }}
      window.episeerrUrl = episeerrUrl;
      const origFetch = window.fetch.bind(window);
      window.fetch = function (input, init) {{
        if (typeof input === "string") return origFetch(episeerrUrl(input), init);
        return origFetch(input, init);
      }};
    }})(window.EPISEERR_URL_BASE);
    </script>
"""
needle = "<head>\n"
if needle not in text:
    sys.exit(0)
with open(path, "w", encoding="utf-8") as handle:
    handle.write(text.replace(needle, needle + snippet, 1))
