#!/usr/bin/python3
"""Police portal forwarder - copies public portal reports from portal01 to case01 (casedb).

Added 2026-12-01. The portal app (/opt/police-reporting/portal.py)
keeps its own SQLite store and is NOT changed. This job runs every minute as the portal's own
user (police-reporting), reads new reports, and INSERTs each one into casedb.portal_reports on
case01 - the "Portal reports" list in the Case Viewer, where staff make a cyber case from it,
send it to Station Records or dismiss it. It connects over TLS (verified against Police-CA)
with the 'portal'@'172.16.20.10' account, which may only INSERT the intake columns (Rev 3 R-04,
case01 30-grants.sql.j2). Sent references are kept in forwarded.sqlite3 next to the portal's
data; portal_ref is UNIQUE on case01 too, so a resend is refused there and counted as sent.

Phone reports (recorded by the portal's Asterisk) carry the WAV and its SHA-256 (not scanned).
"""
import hashlib
import os
import sqlite3
import ssl
import sys

import pymysql

sys.path.insert(0, "/opt/police-reporting")
import portal  # noqa: E402  the portal app: reuse its data path and phone-call import

STATE = portal.DATA / "forwarded.sqlite3"
SQL = ("INSERT INTO portal_reports (portal_ref, source, category, location, occurred, narrative, contact, "
       "submitted_at, attachment_name, attachment, attachment_sha256) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)")
DUPLICATE = 1062  # portal_ref already on case01


def intake_row(r):
    audio = r["audio"]
    return (r["reference"][:20],
            "phone" if r["source"] == "Phone" else "web",
            (r["category"] or "Other")[:40],
            (r["location"] or None) and r["location"][:160],
            (r["occurred"] or None) and r["occurred"][:32],
            r["narrative"] or "",
            (r["contact"] or None) and r["contact"][:160],
            (r["created"] or None) and r["created"][:32],
            f"{r['reference']}.wav" if audio else None,
            audio,
            hashlib.sha256(audio).hexdigest() if audio else None)


def main():
    portal.initialize()
    portal.import_calls()  # voice reports are otherwise imported only when staff open the inbox

    state = sqlite3.connect(STATE)
    state.execute("CREATE TABLE IF NOT EXISTS forwarded (reference TEXT PRIMARY KEY, "
                  "intake_id INTEGER, forwarded_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)")
    done = {row[0] for row in state.execute("SELECT reference FROM forwarded")}

    source = sqlite3.connect(f"file:{portal.DATA / 'reports.sqlite3'}?mode=ro", uri=True)
    source.row_factory = sqlite3.Row
    pending = [r for r in source.execute("SELECT * FROM reports ORDER BY id") if r["reference"] not in done]
    source.close()
    if not pending:
        return 0

    tls = ssl.create_default_context(cafile=os.environ["CASE01_CA"])
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    # Python 3.13+ adds VERIFY_X509_STRICT, which rejects Police-CA (its root cert has no
    # extensions, so Basic Constraints is not marked critical). Chain and hostname are still
    # verified; only that strict-profile check is turned off.
    tls.verify_flags &= ~ssl.VERIFY_X509_STRICT
    db = pymysql.connect(host=os.environ["CASE01_HOST"], port=3306, user=os.environ["CASE01_USER"],
                         password=os.environ["CASE01_PASSWORD"], database="casedb", ssl=tls,
                         charset="utf8mb4", connect_timeout=10, autocommit=False)
    try:
        with db.cursor() as cur:
            for r in pending:
                try:
                    cur.execute(SQL, intake_row(r))
                    db.commit()
                    intake_id, note = cur.lastrowid, f"-> case01 Portal reports #{cur.lastrowid}"
                except pymysql.err.IntegrityError as err:
                    if err.args[0] != DUPLICATE:
                        raise
                    db.rollback()
                    intake_id, note = None, "already on case01 (duplicate reference), marked as sent"
                state.execute("INSERT INTO forwarded (reference, intake_id) VALUES (?, ?)", (r["reference"], intake_id))
                state.commit()
                print(f"{r['reference']} ({r['source']}) {note}", flush=True)
    finally:
        db.close()
        state.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
