#!/usr/bin/env python3
"""Insert Werkzeug ProxyFix so Flask url_for() sees the Krate prefix."""
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    text = handle.read()
if "ProxyFix" in text:
    sys.exit(0)
needle = "app = Flask(__name__)\n"
if needle not in text:
    sys.exit(0)
insert = (
    needle
    + "from werkzeug.middleware.proxy_fix import ProxyFix\n"
    + "app.wsgi_app = ProxyFix(app.wsgi_app, x_for=1, x_proto=1, x_host=1, x_prefix=1)\n"
)
with open(path, "w", encoding="utf-8") as handle:
    handle.write(text.replace(needle, insert, 1))
