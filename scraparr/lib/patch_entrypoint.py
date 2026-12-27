#!/usr/bin/env python3
"""Point Scraparr at SCRAPARR_CONFIG and accept a lowercase general section."""
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
if "import os\n" not in text and "import os\r\n" not in text:
    if "import sys\n" in text:
        text = text.replace("import sys\n", "import os\nimport sys\n", 1)
    else:
        text = "import os\n" + text
old = 'CONFIG_FILE_LOCATION = "/scraparr/config/config.yaml"'
new = 'CONFIG_FILE_LOCATION = os.environ.get("SCRAPARR_CONFIG") or "/scraparr/config/config.yaml"'
if old in text:
    text = text.replace(old, new, 1)
needle = "GENERAL = config_file.get('GENERAL', {})"
repl = (
    "if 'GENERAL' not in config_file and isinstance(config_file.get('general'), dict):\n"
    "    config_file['GENERAL'] = config_file['general']\n"
    "GENERAL = config_file.get('GENERAL', {}) or {}"
)
if needle in text and "config_file['GENERAL'] = config_file['general']" not in text:
    text = text.replace(needle, repl, 1)
path.write_text(text, encoding="utf-8")
