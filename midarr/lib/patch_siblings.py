#!/usr/bin/env python3
"""Let Midarr start when a Radarr or Sonarr sibling is missing."""
from pathlib import Path
import sys

root = Path(sys.argv[1])


def patch(path: Path, env_base: str, env_key: str) -> None:
    if not path.is_file():
        return
    text = path.read_text(encoding="utf-8")
    needle = f'System.get_env("{env_base}")'
    if "krate_optional_sibling" in text or needle not in text:
        return
    old = f'''  def get(url) do
    HTTPoison.get("#{{System.get_env("{env_base}")}}/api/v3/#{{url}}", %{{
      "X-Api-Key" => System.get_env("{env_key}")
    }})'''
    new = f'''  def get(url) do
    # krate_optional_sibling
    base = System.get_env("{env_base}")
    key = System.get_env("{env_key}")
    if base in [nil, ""] or key in [nil, ""] do
      {{:error, :missing_sibling}}
    else
      HTTPoison.get("#{{base}}/api/v3/#{{url}}", %{{
        "X-Api-Key" => key
      }})
    end'''
    if old not in text:
        raise SystemExit(f"unexpected get/1 in {path}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


patch(root / "lib/media_server/movies_index.ex", "RADARR_BASE_URL", "RADARR_API_KEY")
patch(root / "lib/media_server/series_index.ex", "SONARR_BASE_URL", "SONARR_API_KEY")
