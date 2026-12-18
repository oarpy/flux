#!/usr/bin/env python3
"""patch.py status|apply|remove|install|uninstall

Live colors for Claude Desktop. The app is an Electron frame around claude.ai
and has no theme or user-style hook, so Flux adds one: hook.js goes at the
top of the main-process entry inside resources/app.asar. It inserts
~/.config/Claude/flux-theme.css (rendered by the app theme) into every window
and again whenever that file changes. The app refuses a modified app.asar
while its EnableEmbeddedAsarIntegrityValidation fuse is on, so that fuse is
turned off.

  status     on, off or unsupported (no Claude Desktop install folder)
  apply      adds or updates the hook and turns the fuse off (root)
  remove     takes the hook out and turns the fuse back on (root)
  install    apply, plus a pacman hook that applies it again after every
             claude-desktop upgrade, which replaces both files (root)
  uninstall  remove, and the pacman hook with it (root)

Files are swapped in with a rename, so this also works while Claude runs;
the change shows at its next start. FLUX_CLAUDE_APP_DIR picks the install
folder, FLUX_PACMAN_HOOKS and FLUX_CLAUDE_LIB the pacman hook's folders.
"""
import hashlib
import json
import os
import shutil
import struct
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
HOOK = (HERE / "hook.js").read_text(encoding="utf-8")
MARKER = "/* flux-claude-theme-hook"
END = "/* flux-claude-theme-hook end */\n"
FUSE_SENTINEL = b"dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX"
FUSE_ASAR_INTEGRITY = 4  # EnableEmbeddedAsarIntegrityValidation in fuse wire v1
APP_DIRS = ("/usr/lib/claude-desktop", "/opt/claude-desktop", "/opt/Claude")
HOOK_NAME = "flux-claude-desktop.hook"


class PatchError(Exception):
    pass


def app_dir():
    env = os.environ.get("FLUX_CLAUDE_APP_DIR")
    candidates = [env] if env else []
    launcher = shutil.which("claude-desktop")
    if not env and launcher:
        candidates.append(str(Path(launcher).resolve().parent))
    if not env:
        candidates.extend(APP_DIRS)
    for cand in candidates:
        d = Path(cand)
        if (d / "resources" / "app.asar").is_file() and (d / "claude-desktop").is_file():
            return d
    return None


# --- app.asar ---------------------------------------------------------------

def parse_asar(data):
    total = struct.unpack("<I", data[4:8])[0]
    strlen = struct.unpack("<I", data[12:16])[0]
    return json.loads(data[16:16 + strlen]), 8 + total


def entry(header, path):
    node = header
    for part in path.split("/"):
        node = node["files"][part]
    return node


def files_of(node):
    for child in node.get("files", {}).values():
        if "files" in child:
            yield from files_of(child)
        else:
            yield child


def main_entry(data, header, data_start):
    pkg = entry(header, "package.json")
    start = data_start + int(pkg["offset"])
    main = json.loads(data[start:start + pkg["size"]])["main"]
    return main.removeprefix("./").lstrip("/")


def read_entry(data, data_start, ent):
    start = data_start + int(ent["offset"])
    return data[start:start + ent["size"]]


def original_body(text):
    """The entry without any hook Flux put in front of it."""
    if not text.startswith(MARKER):
        return text
    end = text.find(END)
    if end >= 0:
        return text[end + len(END):]
    # hooks from before the end marker: the bundle starts with "use strict"
    start = text.find('"use strict"')
    if start < 0:
        raise PatchError("cannot find the app's own code behind an old hook")
    return text[start:]


def integrity(content, block_size):
    blocks = [hashlib.sha256(content[i:i + block_size]).hexdigest()
              for i in range(0, max(len(content), 1), block_size)]
    return hashlib.sha256(content).hexdigest(), blocks


def rebuild(data, header, data_start, path, content):
    """The archive with the file at path replaced by content."""
    ent = entry(header, path)
    if ent.get("unpacked"):
        raise PatchError(path + " is unpacked")
    off, old_size = int(ent["offset"]), ent["size"]
    delta = len(content) - old_size
    ent["size"] = len(content)
    if isinstance(ent.get("integrity"), dict):
        block = int(ent["integrity"].get("blockSize") or 4194304)
        ent["integrity"]["hash"], ent["integrity"]["blocks"] = integrity(content, block)
    for other in files_of(header):
        if other is not ent and "offset" in other and int(other["offset"]) > off:
            other["offset"] = str(int(other["offset"]) + delta)
    blob = json.dumps(header, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    pad = (4 - len(blob) % 4) % 4
    payload = 4 + len(blob) + pad
    out = bytearray(struct.pack("<IIII", 4, 4 + payload, payload, len(blob)))
    out += blob + b"\x00" * pad
    out += data[data_start:data_start + off]
    out += content
    out += data[data_start + off + old_size:]
    return bytes(out)


def asar_state(asar):
    data = asar.read_bytes()
    header, data_start = parse_asar(data)
    path = main_entry(data, header, data_start)
    text = read_entry(data, data_start, entry(header, path)).decode("utf-8")
    return data, header, data_start, path, text


# --- fuses -------------------------------------------------------------------

def fuse_offset(binary):
    data = binary.read_bytes()
    at = data.find(FUSE_SENTINEL)
    if at < 0 or data.find(FUSE_SENTINEL, at + 1) >= 0:
        raise PatchError("no single fuse wire in " + str(binary))
    head = at + len(FUSE_SENTINEL)
    version, count = data[head], data[head + 1]
    if version != 1 or count <= FUSE_ASAR_INTEGRITY:
        raise PatchError("unknown fuse wire v%d in %s" % (version, binary))
    return data, head + 2 + FUSE_ASAR_INTEGRITY


def integrity_fuse(binary):
    data, at = fuse_offset(binary)
    return chr(data[at])


def replace_file(path, content):
    """Swap content in with a rename, keeping mode and owner."""
    st = path.stat()
    fd, tmp = tempfile.mkstemp(prefix="." + path.name + ".", dir=str(path.parent))
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(content)
        os.chmod(tmp, st.st_mode & 0o7777)
        try:
            os.chown(tmp, st.st_uid, st.st_gid)
        except PermissionError:
            pass
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def set_integrity_fuse(binary, value):
    data, at = fuse_offset(binary)
    if data[at:at + 1] == value:
        return False
    replace_file(binary, data[:at] + value + data[at + 1:])
    return True


# --- commands ------------------------------------------------------------------

def need_dir():
    d = app_dir()
    if d is None:
        raise PatchError("unsupported")
    return d


def status():
    d = app_dir()
    if d is None:
        return "unsupported"
    try:
        text = asar_state(d / "resources" / "app.asar")[4]
        fuse = integrity_fuse(d / "claude-desktop")
    except (OSError, ValueError, KeyError, PatchError):
        return "off"
    return "on" if text.startswith(HOOK) and fuse == "0" else "off"


def apply():
    d = need_dir()
    asar = d / "resources" / "app.asar"
    data, header, data_start, path, text = asar_state(asar)
    wanted = HOOK + original_body(text)
    # the fuse goes first: a patched archive with the check still on won't start
    set_integrity_fuse(d / "claude-desktop", b"0")
    if text != wanted:
        replace_file(asar, rebuild(data, header, data_start, path, wanted.encode("utf-8")))


def remove():
    d = need_dir()
    asar = d / "resources" / "app.asar"
    data, header, data_start, path, text = asar_state(asar)
    body = original_body(text)
    if body != text:
        replace_file(asar, rebuild(data, header, data_start, path, body.encode("utf-8")))
    set_integrity_fuse(d / "claude-desktop", b"1")


def hook_paths():
    hooks = Path(os.environ.get("FLUX_PACMAN_HOOKS", "/etc/pacman.d/hooks"))
    lib = Path(os.environ.get("FLUX_CLAUDE_LIB", "/usr/local/lib/flux/claude-desktop"))
    return hooks / HOOK_NAME, lib


def install():
    d = need_dir()
    apply()
    hook, lib = hook_paths()
    if not (Path("/etc/pacman.conf").is_file() or "FLUX_PACMAN_HOOKS" in os.environ):
        return
    lib.mkdir(parents=True, exist_ok=True)
    for name in ("patch.py", "hook.js"):
        shutil.copyfile(HERE / name, lib / name)
        os.chmod(lib / name, 0o644)
    rel = str(d).lstrip("/")
    hook.parent.mkdir(parents=True, exist_ok=True)
    hook.write_text(
        "[Trigger]\nOperation = Install\nOperation = Upgrade\nType = Path\n"
        f"Target = {rel}/claude-desktop\nTarget = {rel}/resources/app.asar\n\n"
        "[Action]\nDescription = Keeping Flux colors in Claude Desktop...\n"
        "When = PostTransaction\n"
        f"Exec = /usr/bin/env FLUX_CLAUDE_APP_DIR={d} /usr/bin/python3 -I {lib}/patch.py apply\n",
        encoding="utf-8")


def uninstall():
    remove()
    hook, lib = hook_paths()
    hook.unlink(missing_ok=True)
    for name in ("patch.py", "hook.js"):
        (lib / name).unlink(missing_ok=True)
    try:
        lib.rmdir()
    except OSError:
        pass


def main(argv):
    commands = {"apply": apply, "remove": remove, "install": install, "uninstall": uninstall}
    if len(argv) != 2 or argv[1] not in list(commands) + ["status"]:
        print(__doc__.strip().splitlines()[0], file=sys.stderr)
        return 64
    if argv[1] == "status":
        print(status())
        return 0
    try:
        commands[argv[1]]()
    except PatchError as exc:
        if str(exc) == "unsupported":
            return 2
        print("patch.py: %s" % exc, file=sys.stderr)
        return 1
    except (OSError, ValueError, KeyError) as exc:
        print("patch.py: %s" % exc, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
