#!/usr/bin/python3
import json
import os
import pwd
import re
import stat
import sys
import tempfile


CREDENTIALS_RELATIVE_PATH = ".config/omarchy/plugins/hat.wifi-share/credentials.json"
HOSTAPD_CONFIG = "/etc/hostapd/omarchy-wifi-share.conf"
MAX_CREDENTIAL_FILE_SIZE = 4096
MAX_TEMPLATE_SIZE = 1024 * 1024


def fail(message):
    raise ValueError(message)


def read_file(path, expected_uid, max_size, private=False):
    fd = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NOFOLLOW)
    try:
        metadata = os.fstat(fd)
        if not stat.S_ISREG(metadata.st_mode) or metadata.st_uid != expected_uid:
            fail("A required file has unexpected ownership or type.")
        if private and stat.S_IMODE(metadata.st_mode) & 0o077:
            fail("The credentials file must be private (mode 600).")
        contents = os.read(fd, max_size + 1)
        if len(contents) > max_size:
            fail("A required file is unexpectedly large.")
        return contents, metadata
    finally:
        os.close(fd)


def load_credentials(uid):
    account = pwd.getpwuid(uid)
    path = os.path.join(account.pw_dir, CREDENTIALS_RELATIVE_PATH)
    contents, _ = read_file(path, uid, MAX_CREDENTIAL_FILE_SIZE, private=True)
    credentials = json.loads(contents.decode("utf-8"))
    if not isinstance(credentials, dict):
        fail("The credentials file has an invalid format.")

    ssid = credentials.get("ssid")
    password = credentials.get("passphrase")
    if not isinstance(ssid, str) or not 1 <= len(ssid.encode("utf-8")) <= 32:
        fail("The network name must be 1–32 UTF-8 bytes.")
    if any(ord(character) < 0x20 or ord(character) == 0x7F for character in ssid):
        fail("The network name cannot contain control characters.")
    if not isinstance(password, str) or not 8 <= len(password) <= 63:
        fail("The password must contain 8–63 printable ASCII characters.")
    if any(ord(character) < 0x20 or ord(character) > 0x7E for character in password):
        fail("The password must contain 8–63 printable ASCII characters.")
    return ssid, password


def read_hostapd_config():
    contents, metadata = read_file(HOSTAPD_CONFIG, 0, MAX_TEMPLATE_SIZE)
    if stat.S_IMODE(metadata.st_mode) & 0o077:
        fail("The hostapd configuration must be private.")
    return contents.decode("utf-8"), metadata


def updated_config(contents, ssid, password):
    replacements = {"ssid": ssid, "wpa_passphrase": password}
    found = {key: 0 for key in replacements}
    result = []

    for line in contents.splitlines(keepends=True):
        match = re.match(r"^(ssid|wpa_passphrase)=", line)
        if match is None:
            result.append(line)
            continue

        key = match.group(1)
        found[key] += 1
        if found[key] > 1:
            fail("The hostapd template contains duplicate credential fields.")
        ending = "\r\n" if line.endswith("\r\n") else "\n" if line.endswith("\n") else ""
        result.append(f"{key}={replacements[key]}{ending}")

    if any(count != 1 for count in found.values()):
        fail("The hostapd template is missing a credential field.")
    return "".join(result)


def write_hostapd_config(contents, metadata):
    directory = os.path.dirname(HOSTAPD_CONFIG)
    fd, temporary_path = tempfile.mkstemp(prefix=".omarchy-wifi-share-", dir=directory)
    try:
        os.fchown(fd, metadata.st_uid, metadata.st_gid)
        os.fchmod(fd, stat.S_IMODE(metadata.st_mode))
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as output:
            output.write(contents)
            output.flush()
            os.fsync(output.fileno())
        os.replace(temporary_path, HOSTAPD_CONFIG)
        directory_fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    finally:
        if os.path.exists(temporary_path):
            os.unlink(temporary_path)


def main():
    if os.geteuid() != 0:
        fail("This helper must run with administrator authorization.")
    caller_uid = int(os.environ.get("PKEXEC_UID", "-1"))
    if caller_uid <= 0:
        fail("Could not identify the requesting user.")
    if sys.argv[1:] not in ([], ["--check"]):
        fail("Unexpected arguments.")

    ssid, password = load_credentials(caller_uid)
    template, metadata = read_hostapd_config()
    result = updated_config(template, ssid, password)

    if sys.argv[1:] == ["--check"]:
        print("Hotspot credentials validated.")
        return 0

    write_hostapd_config(result, metadata)
    print("Hotspot details updated. Restart Wi-Fi Share to apply them.")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, UnicodeError, ValueError, json.JSONDecodeError, KeyError) as error:
        print(f"omarchy-wifi-share-configure: {error}", file=sys.stderr)
        raise SystemExit(1)