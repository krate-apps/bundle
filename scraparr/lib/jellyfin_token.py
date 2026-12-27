#!/usr/bin/env python3
"""Read the Krate Jellyfin API token from the instance database."""
import sqlite3
import sys

db, label = sys.argv[1], sys.argv[2]
try:
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    row = con.execute(
        "SELECT AccessToken FROM ApiKeys WHERE Name = ? ORDER BY Id DESC LIMIT 1",
        (label,),
    ).fetchone()
except sqlite3.Error:
    row = None
token = (row[0] if row else "") or ""
if len(token) == 32 and all(c in "0123456789abcdefABCDEF" for c in token):
    print(token)
