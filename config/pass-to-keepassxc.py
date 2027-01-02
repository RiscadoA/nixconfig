"""One-off import of a pass store into a new KeePassXC database.

The plaintext XML only ever exists in $XDG_RUNTIME_DIR (memory, owner-only) and
is removed when the script exits.
"""

import base64
import os
import pathlib
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

USER_KEYS = {"user", "username", "login", "email"}
URL_KEYS = {"url", "website"}


def parse(name, text):
    """Map a pass entry (path without .gpg, decrypted text) to KeePass fields."""
    password, _, rest = text.partition("\n")
    fields = {"Password": password.rstrip("\r")}
    notes = []
    for line in rest.splitlines():
        key, sep, value = line.partition(":")
        key, value = key.strip().lower(), value.strip()
        if line.startswith("otpauth://"):
            fields.setdefault("otp", line.strip())
        elif sep and value and key in USER_KEYS and "UserName" not in fields:
            fields["UserName"] = value
        elif sep and value and key in URL_KEYS and "URL" not in fields:
            fields["URL"] = value
        else:
            notes.append(line)

    *groups, title = name.split("/")
    # site/user@example.com: the directory names the site, the file the account.
    if "@" in title and groups:
        fields.setdefault("UserName", title)
        title = groups.pop()
    # The browser extension matches entries by URL.
    if "." in title and " " not in title and "@" not in title:
        fields.setdefault("URL", f"https://{title}")

    fields["Title"] = title
    fields["Notes"] = "\n".join(notes).strip()
    return groups, fields


def add(parent, tag, text=None):
    element = ET.SubElement(parent, tag)
    element.text = text
    return element


def new_group(parent, name):
    group = add(parent, "Group")
    add(group, "UUID", base64.b64encode(os.urandom(16)).decode())
    add(group, "Name", name)
    return group


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: pass-to-keepassxc.py <new database.kdbx>")
    database = pathlib.Path(sys.argv[1]).expanduser()
    if database.exists():
        sys.exit(f"{database} already exists; not overwriting it.")
    store = pathlib.Path(os.environ.get("PASSWORD_STORE_DIR", "~/.password-store")).expanduser()
    files = sorted(store.rglob("*.gpg"))
    if not files:
        sys.exit(f"No entries found in {store}.")

    root = ET.Element("KeePassFile")
    add(root, "Meta")
    top = new_group(add(root, "Root"), "Passwords")
    groups = {(): top}

    for number, file in enumerate(files, 1):
        name = file.relative_to(store).with_suffix("").as_posix()
        print(f"\rDecrypting {number}/{len(files)}", end="", flush=True)
        result = subprocess.run(["gpg", "--quiet", "--decrypt", str(file)], capture_output=True)
        if result.returncode:
            sys.exit(f"\nCould not decrypt {name}, nothing was imported:\n{result.stderr.decode()}")
        path, fields = parse(name, result.stdout.decode(errors="replace"))

        parent = ()
        for part in path:
            child = parent + (part,)
            if child not in groups:
                groups[child] = new_group(groups[parent], part)
            parent = child

        entry = add(groups[parent], "Entry")
        add(entry, "UUID", base64.b64encode(os.urandom(16)).decode())
        for key, value in fields.items():
            string = add(entry, "String")
            add(string, "Key", key)
            # XML can't hold most control characters.
            add(string, "Value", "".join(c for c in value if c >= " " or c in "\t\n"))
    print()

    database.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=os.environ["XDG_RUNTIME_DIR"], suffix=".xml") as xml:
        ET.ElementTree(root).write(xml, encoding="utf-8", xml_declaration=True)
        xml.flush()
        print("Choose the master password for the new database. Do not leave it empty.")
        subprocess.run(["keepassxc-cli", "import", "--set-password", "--decryption-time", "1000",
                        xml.name, str(database)], check=True)
    print(f"Imported {len(files)} entries into {database}")


if __name__ == "__main__":
    main()
