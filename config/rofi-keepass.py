"""The old rofi-pass menu, for a KeePass database.

Entry names are cached so the list opens instantly, as it did when they were
file names. The master password is kept in the kernel keyring for an hour.
"""

import collections
import os
import pathlib
import subprocess
import sys

from pykeepass import PyKeePass
from pykeepass.exceptions import CredentialsError

DATABASE = pathlib.Path.home() / "passwords/passwords.kdbx"
CACHE = pathlib.Path.home() / ".cache/rofi-keepass"
KEY = "rofi-keepass"
TIMEOUT = "3600"


def run(*args, stdin=None):
    return subprocess.run(args, input=stdin, capture_output=True, text=True)


def menu(prompt, lines, *extra):
    result = run("rofi", "-i", "-dmenu", "-p", prompt, *extra, stdin="\n".join(lines))
    if result.returncode or not result.stdout.rstrip("\n"):
        sys.exit()
    return result.stdout.rstrip("\n")


def unlock():
    found = run("keyctl", "search", "@u", "user", KEY)
    if not found.returncode:
        stored = run("keyctl", "pipe", found.stdout.strip())
        if not stored.returncode:
            try:
                return PyKeePass(DATABASE, password=stored.stdout)
            except CredentialsError:
                pass  # The master password changed.
    while True:
        password = menu("master password", [], "-password")
        try:
            database = PyKeePass(DATABASE, password=password)
        except CredentialsError:
            continue
        added = run("keyctl", "padd", "user", KEY, "@u", stdin=password)
        if not added.returncode:
            run("keyctl", "timeout", added.stdout.strip(), TIMEOUT)
        return database


def label_entries(database):
    """Name entries by group path, adding the user where that helps tell them apart."""
    entries = [e for e in database.entries if "Recycle Bin" not in e.path]
    paths = ["/".join(part or "" for part in e.path) for e in entries]
    count = collections.Counter(paths)
    labels = {}
    for path, entry in zip(paths, entries):
        user = entry.username or ""
        label = f"{path}/{user}" if "@" in user or (user and count[path] > 1) else path
        while label in labels:
            label += " (2)"
        labels[label] = entry
    return labels


def save_names(labels):
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    CACHE.write_text("\n".join(sorted(labels, key=str.lower)))
    CACHE.chmod(0o600)


def main():
    labels = None
    if not CACHE.exists():
        labels = label_entries(unlock())
        save_names(labels)
    choice = menu("pass", CACHE.read_text().splitlines())
    if labels is None:
        labels = label_entries(unlock())
        save_names(labels)
    if choice not in labels:
        run("rofi", "-e", f"'{choice}' is no longer in the database. Try again.")
        sys.exit(1)
    # Not capture_output: wl-copy stays running and would hold the pipes open.
    subprocess.run(["wl-copy", "--sensitive"], input=labels[choice].password or "", text=True, check=True)


if __name__ == "__main__":
    os.umask(0o077)
    main()
