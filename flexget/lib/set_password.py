#!/usr/bin/env python3
"""Set FlexGet web passwords from a private file; generate a stronger secret if needed."""
import os
import secrets
import string
from pathlib import Path

import zxcvbn
from flexget import log
from flexget.manager import Manager
from flexget.utils.database import with_session
from flexget.webserver import User, change_password
from werkzeug.security import check_password_hash

cfg = os.environ["FG_CFG"]
username = os.environ["FG_USER"]
password = Path(os.environ["FG_PASSFILE"]).read_text(encoding="utf-8").rstrip("\n")
out_path = Path(os.environ["FG_OUTFILE"])


def score(value):
    return int(zxcvbn.zxcvbn(value, user_inputs=[username, "flexget"]).get("score", 0))


if score(password) < 3:
    alphabet = string.ascii_letters + string.digits
    password = ""
    for _ in range(48):
        candidate = "".join(secrets.choice(alphabet) for _ in range(20))
        if any(c.isupper() for c in candidate) and any(c.isdigit() for c in candidate) and score(candidate) >= 3:
            password = candidate
            break
    if not password:
        raise SystemExit("flexget: could not generate a strong web password")

log.initialize()
manager = Manager(["-c", cfg, "web", "showtoken"])
with manager.acquire_lock():
    manager.initialize()
    change_password(username=username, password=password)
    if username != "flexget":
        change_password(username="flexget", password=password)

    @with_session
    def finalize(session=None):
        for name in {username, "flexget"}:
            user = session.query(User).filter(User.name == name).first()
            if user is None or not user.password or not check_password_hash(user.password, password):
                raise SystemExit("flexget: web password hash missing")

    finalize()
out_path.write_text(password + "\n", encoding="utf-8")
os.chmod(out_path, 0o600)
