#!/usr/bin/env python3
"""Create an encrypted, local Supabase logical DB backup; never upload data."""
import argparse
import datetime as dt
import getpass
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
from urllib.parse import urlsplit

PROJECT_REF = "rblwvzokyblnmmdscvsd"

def run(args, label):
    # Do not print CLI output: connection URLs and database contents are sensitive.
    proc = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if proc.returncode:
        raise RuntimeError(label + " failed; no backup published. Check local configuration privately.")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path,
                        help="Private directory on an encrypted disk, outside Git repositories")
    parser.add_argument("--recipient", required=True,
                        help="GPG public key fingerprint; keep its private key separately")
    opts = parser.parse_args()
    out = opts.output.expanduser().resolve()
    root = Path(__file__).resolve().parent.parent
    if out == root or root in out.parents or any((p / ".git").exists() for p in (out, *out.parents)):
        raise RuntimeError("Choose a backup directory outside all Git repositories.")
    for tool in ("supabase", "gpg"):
        if not shutil.which(tool):
            raise RuntimeError("Missing executable: " + tool)
    out.mkdir(parents=True, exist_ok=True, mode=0o700)
    url = os.environ.get("JJACK_BACKUP_DB_URL") or getpass.getpass("dott session pooler connection URL (hidden): ")
    parsed = urlsplit(url)
    if (parsed.scheme not in ("postgres", "postgresql")
            or not parsed.hostname or not parsed.hostname.endswith(".pooler.supabase.com")
            or parsed.username != "postgres." + PROJECT_REF or parsed.port != 5432
            or parsed.path != "/postgres"):
        raise RuntimeError("Expected the dott project Session pooler connection on port 5432.")
    run(["gpg", "--batch", "--list-keys", opts.recipient], "Recipient key check")
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    destination = out / ("dott-db-" + stamp + ".tar.gz.gpg")
    with tempfile.TemporaryDirectory(prefix=".dott-backup-", dir=out) as temp:
        work = Path(temp)
        dumps = [
            ("roles.sql", ["--role-only"]),
            ("schema.sql", []),
            ("data.sql", ["--data-only", "--use-copy", "-x", "storage.buckets_vectors", "-x", "storage.vector_indexes"]),
            ("history_schema.sql", ["--schema", "supabase_migrations"]),
            ("history_data.sql", ["--schema", "supabase_migrations", "--data-only", "--use-copy"]),
        ]
        for filename, flags in dumps:
            target = work / filename
            run(["supabase", "db", "dump", "--remote=" + url, "--yes", "-f", str(target), *flags], filename)
            if not target.is_file() or target.stat().st_size == 0:
                raise RuntimeError("Missing or empty dump: " + filename)
        archive = work / "backup.tar.gz"
        with tarfile.open(archive, "w:gz") as bundle:
            for filename, _ in dumps:
                bundle.add(work / filename, arcname=filename)
        encrypted = work / "backup.tar.gz.gpg"
        run(["gpg", "--batch", "--yes", "--encrypt", "--recipient", opts.recipient,
             "--output", str(encrypted), str(archive)], "Backup encryption")
        if not encrypted.is_file() or encrypted.stat().st_size == 0:
            raise RuntimeError("Encryption did not produce a file.")
        # Same filesystem: publish only after all stages succeed.
        os.replace(encrypted, destination)
    with destination.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    destination.with_suffix(destination.suffix + ".sha256").write_text(
        digest + "  " + destination.name + "\n", encoding="ascii")
    print("Encrypted DB backup created:", destination)
    print("SHA256:", digest)
    print("Storage objects, secret values and actual restore tests are separate requirements.")

if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError) as exc:
        # Avoid exposing a malformed URL or OS error with sensitive arguments.
        print(str(exc) if isinstance(exc, RuntimeError) else "Backup failed; verify local settings privately.")
        raise SystemExit(1)
