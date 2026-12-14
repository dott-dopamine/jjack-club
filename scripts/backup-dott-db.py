#!/usr/bin/env python3
"""Create an encrypted, local Supabase logical DB backup; never upload data."""
import argparse
import datetime as dt
import getpass
import hashlib
import io
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
from urllib.parse import quote, urlsplit

PROJECT_REF = "rblwvzokyblnmmdscvsd"

def run(args, label):
    # Do not print CLI output: connection URLs and database contents are sensitive.
    proc = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if proc.returncode:
        raise RuntimeError(label + " failed; no backup published. Check local configuration privately.")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path,
                        help="Private local directory outside Git repositories and cloud-sync folders")
    parser.add_argument("--recipient", required=True,
                        help="GPG public key fingerprint; keep its private key separately")
    opts = parser.parse_args()
    out = opts.output.expanduser().resolve()
    if any((p / ".git").exists() for p in (out, *out.parents)):
        raise RuntimeError("Choose a backup directory outside all Git repositories.")
    for tool in ("supabase", "gpg"):
        if not shutil.which(tool):
            raise RuntimeError("Missing executable: " + tool)
    out.mkdir(parents=True, exist_ok=True, mode=0o700)
    url = os.environ.get("JJACK_BACKUP_DB_URL") or getpass.getpass("Paste dott Session pooler URL (hidden): ").strip()
    if "[YOUR-PASSWORD]" in url:
        password = getpass.getpass("Database password (hidden): ")
        if not password:
            raise RuntimeError("Database password is required.")
        url = url.replace("[YOUR-PASSWORD]", quote(password, safe=""), 1)
        del password
    parsed = urlsplit(url)
    if (parsed.scheme not in ("postgres", "postgresql")
            or not parsed.hostname or not parsed.hostname.endswith(".pooler.supabase.com")
            or parsed.username != "postgres." + PROJECT_REF or parsed.port != 5432
            or parsed.path != "/postgres" or not parsed.password):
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
        # SQL and archive are held in process memory, not written as plaintext files.
        # OS paging/crash dumps and privileged local inspection remain risks on an
        # unencrypted disk. Run on a trusted PC; this is not full-disk encryption.
        archive = io.BytesIO()
        with tarfile.open(fileobj=archive, mode="w:gz") as bundle:
            for filename, flags in dumps:
                print("Backing up " + filename + " ...", flush=True)
                proc = subprocess.run(
                    ["supabase", "db", "dump", "--remote=" + url, *flags],
                    stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                )
                if proc.returncode or not proc.stdout.strip():
                    raise RuntimeError(filename + " failed or empty; no backup published. Check local DB credentials, Docker and network privately.")
                if filename in ("schema.sql", "data.sql") and b"jjack_private" not in proc.stdout:
                    raise RuntimeError(filename + " missing expected jjack_private schema; no backup published.")
                info = tarfile.TarInfo(filename)
                info.size = len(proc.stdout)
                info.mode = 0o600
                bundle.addfile(info, io.BytesIO(proc.stdout))
                del proc
        encrypted = work / "backup.tar.gz.gpg"
        proc = subprocess.run(
            ["gpg", "--batch", "--yes", "--encrypt", "--recipient", opts.recipient,
             "--output", str(encrypted)],
            input=archive.getvalue(), stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )
        archive.close()
        if proc.returncode:
            raise RuntimeError("Backup encryption failed; no backup published.")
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
