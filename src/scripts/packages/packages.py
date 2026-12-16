#!/usr/bin/env python3
"""Package search and install backend for the launcher's Packages tab.

search <repo|aur> <terms...>
    Prints one JSON object: {"source", "helper", "results": [...], "error"}.
    Official results come from pacman; AUR results from yay, or paru when
    yay is missing.

install [--cols N] <repo|aur> <package>
    Runs the install inside a pseudo-terminal and prints one JSON event per
    line on stdout:
        {"t": "line", "d": text}      a finished output line
        {"t": "partial", "d": text}   the line being written (progress bars)
        {"t": "prompt", "on": bool, "retry": bool}
        {"t": "refused"}              a password arrived with nothing asking
        {"t": "exit", "code": int}
    Commands are read from stdin, one per line:
        P<password>   answer a pending password prompt
        C             interrupt the install (Ctrl+C in the terminal)

The password only travels from stdin to the pty. It is never echoed (the pty
starts with echo off, and a password is refused unless echo is off and a
prompt is waiting), never written to stdout, never logged and never placed
in arguments, the environment or files.
"""

import codecs
import errno
import fcntl
import json
import os
import pty
import re
import select
import shutil
import signal
import struct
import subprocess
import sys
import termios

SEARCH_TIMEOUT = 25
RESULT_LIMIT = 40
MIN_QUERY = 2

# Fixed sudo prompt, so it can be recognised whatever the locale is.
SUDO_PROMPT = "[sudo] password for %p: "
PROMPT_RE = re.compile(r"(\[sudo\][^\n]*|[Pp]assword[^\n]*):\s*$")

PKG_RE = re.compile(r"^[A-Za-z0-9@_+][A-Za-z0-9@._+-]*$")
REPO_RE = re.compile(r"^[A-Za-z0-9_-]+$")

ANSI_RE = re.compile(
    r"\x1b\[[0-?]*[ -/]*[@-~]"        # CSI
    r"|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)"  # OSC
    r"|\x1b[PX^_][^\x1b]*\x1b\\"      # DCS / SOS / PM / APC
    r"|\x1b[@-Z\\-_]"                 # two-byte escapes
    r"|\x1b[()][0-9A-Za-z]"           # charset selection
)
# An escape sequence cut off at the end of a chunk.
ANSI_PARTIAL_RE = re.compile(r"\x1b(?:\[[0-?]*[ -/]*|\][^\x07\x1b]*|[PX^_][^\x1b]*|[()])?$")
SPLIT_RE = re.compile("(\r\n|\n|\r|\x08)")
CONTROL_RE = re.compile(r"[\x00-\x07\x0b\x0c\x0e-\x1f\x7f]")

HEADER_RE = re.compile(r"^(?P<repo>[^\s/]+)/(?P<name>\S+)\s+(?P<version>\S+)(?P<rest>.*)$")
INSTALLED_RE = re.compile(r"[\[(]installed(?::\s*(?P<ver>[^\])]+))?[\])]", re.IGNORECASE)
VOTES_RE = re.compile(r"[(\[]\+(?P<votes>\d+)\s+~?(?P<pop>[\d.]+)[)\]]")
OUTDATED_RE = re.compile(r"out-of-date", re.IGNORECASE)
ERE_SPECIALS = set(".[]{}()\\*+?^$|")


def strip_ansi(text):
    return ANSI_RE.sub("", text)


def emit(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


# --------------------------------------------------------------------------
# search


def aur_helper():
    for name in ("yay", "paru"):
        if shutil.which(name):
            return name
    return ""


def escape_ere(term):
    return "".join("\\" + c if c in ERE_SPECIALS else c for c in term)


def parse_search(text, source):
    results = []
    current = None
    for raw in strip_ansi(text).splitlines():
        if not raw.strip():
            continue
        if raw[0] in " \t":
            if current is not None:
                desc = raw.strip()
                current["description"] = (current["description"] + " " + desc).strip()
            continue
        m = HEADER_RE.match(raw)
        if not m:
            current = None
            continue
        rest = m.group("rest")
        inst = INSTALLED_RE.search(rest)
        votes = VOTES_RE.search(rest)
        current = {
            "source": source,
            "repo": m.group("repo"),
            "name": m.group("name"),
            "version": m.group("version"),
            "description": "",
            "installed": inst is not None,
            "installedVersion": (inst.group("ver") or "").strip() if inst else "",
            "votes": int(votes.group("votes")) if votes else 0,
            "outOfDate": bool(OUTDATED_RE.search(rest)),
        }
        results.append(current)
    return results


def rank(results, terms):
    q = " ".join(terms).lower()
    first = terms[0].lower() if terms else ""

    def key(item):
        name = item["name"].lower()
        if name == q or name == first:
            tier = 0
        elif name.startswith(first):
            tier = 1
        elif first in name:
            tier = 2
        else:
            tier = 3
        return (tier, -item["votes"], len(name))

    # sorted() is stable, so pacman's own repo order is kept within a tier.
    return sorted(results, key=key)


def search(source, terms):
    terms = [t for t in terms if t.strip()]
    out = {"source": source, "helper": "", "results": [], "error": ""}
    if len(" ".join(terms)) < MIN_QUERY:
        out["error"] = "short_query"
        return out

    env = dict(os.environ, LC_ALL="C", NO_COLOR="1")
    if source == "repo":
        cmd = ["pacman", "-Ss", "--"] + [escape_ere(t) for t in terms]
    elif source == "aur":
        helper = aur_helper()
        out["helper"] = helper
        if not helper:
            out["error"] = "no_helper"
            return out
        cmd = [helper, "-Ssa", "--"] + terms
    else:
        out["error"] = "bad_source"
        return out

    try:
        proc = subprocess.run(
            cmd,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            errors="replace",
            env=env,
            timeout=SEARCH_TIMEOUT,
        )
    except subprocess.TimeoutExpired:
        out["error"] = "timeout"
        return out
    except OSError:
        out["error"] = "failed"
        return out

    results = parse_search(proc.stdout, source)
    # pacman and yay exit 1 when nothing matches; that is not an error.
    if proc.returncode not in (0, 1) and not results:
        out["error"] = "failed"
    out["results"] = rank(results, terms)[:RESULT_LIMIT]
    return out


# --------------------------------------------------------------------------
# install


def install_command(source, package):
    if source == "repo":
        repo, _, name = package.rpartition("/")
        if not PKG_RE.match(name) or (repo and not REPO_RE.match(repo)):
            return None
        return ["sudo", "pacman", "-S", "--noconfirm", "--", package]
    if source == "aur":
        if not PKG_RE.match(package):
            return None
        helper = aur_helper()
        if helper == "yay":
            return ["yay", "-S", "--aur", "--noconfirm", "--sudoloop",
                    "--answerdiff", "None", "--answerclean", "None",
                    "--answeredit", "None", "--", package]
        if helper == "paru":
            return ["paru", "-S", "--aur", "--noconfirm", "--sudoloop",
                    "--skipreview", "--", package]
    return None


class Screen:
    """Turns raw pty output into finished lines and the live last line."""

    def __init__(self):
        self.decoder = codecs.getincrementaldecoder("utf-8")(errors="replace")
        self.pending = ""
        self.line = ""
        self.last_partial = None
        self.lines = 0

    def feed(self, data):
        text = self.pending + self.decoder.decode(data)
        m = ANSI_PARTIAL_RE.search(text)
        if m:
            self.pending = text[m.start():]
            text = text[:m.start()]
        elif text.endswith("\r"):
            # Might be the first half of a \r\n split across reads.
            self.pending = "\r"
            text = text[:-1]
        else:
            self.pending = ""
        text = strip_ansi(text)

        for part in SPLIT_RE.split(text):
            if part in ("\r\n", "\n"):
                emit({"t": "line", "d": self.line})
                self.line = ""
                self.last_partial = None
                self.lines += 1
            elif part == "\r":
                self.line = ""
            elif part == "\x08":
                self.line = self.line[:-1]
            elif part:
                self.line += CONTROL_RE.sub("", part.replace("\t", "    "))

        if self.line != self.last_partial:
            self.last_partial = self.line
            emit({"t": "partial", "d": self.line})

    def flush(self):
        self.pending = ""
        if self.line:
            emit({"t": "line", "d": self.line})
            self.line = ""
            self.last_partial = None


def echo_is_off(fd):
    try:
        return not (termios.tcgetattr(fd)[3] & termios.ECHO)
    except termios.error:
        return False


def spawn(argv, cols, rows):
    env = dict(os.environ)
    env.update({
        "SUDO_PROMPT": SUDO_PROMPT,
        "TERM": "dumb",
        "NO_COLOR": "1",
        "PAGER": "cat",
        "GIT_PAGER": "cat",
        "GIT_TERMINAL_PROMPT": "0",
        "COLUMNS": str(cols),
        "LINES": str(rows),
    })
    pid, master = pty.fork()
    if pid == 0:
        try:
            attrs = termios.tcgetattr(0)
            attrs[3] &= ~(termios.ECHO | termios.ECHONL)
            attrs[1] &= ~termios.ONLCR
            termios.tcsetattr(0, termios.TCSANOW, attrs)
            fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
            os.execvpe(argv[0], argv, env)
        except OSError as e:
            os.write(2, ("flux: cannot run %s: %s\n" % (argv[0], e.strerror)).encode())
        os._exit(127)
    return pid, master


def install(source, package, cols, rows=40):
    argv = install_command(source, package)
    if argv is None:
        emit({"t": "line", "d": "flux: invalid package or no AUR helper available"})
        emit({"t": "exit", "code": 2})
        return 2

    # Shown so the user knows what is running; it never contains secrets.
    emit({"t": "line", "d": "$ " + " ".join(argv)})

    pid, master = spawn(argv, cols, rows)
    screen = Screen()
    awaiting = False
    lines_at_password = None
    stdin_open = True
    inbuf = bytearray()
    status = None

    def on_term(signum, frame):
        try:
            os.write(master, b"\x03")
        except OSError:
            pass

    signal.signal(signal.SIGTERM, on_term)
    signal.signal(signal.SIGHUP, on_term)

    def handle_command(cmd):
        nonlocal awaiting, lines_at_password
        if cmd[:1] == b"C":
            os.write(master, b"\x03")
        elif cmd[:1] == b"P":
            if awaiting and echo_is_off(master):
                payload = bytearray(cmd[1:])
                payload += b"\n"
                try:
                    os.write(master, payload)
                finally:
                    for i in range(len(payload)):
                        payload[i] = 0
                awaiting = False
                lines_at_password = screen.lines
                emit({"t": "prompt", "on": False, "retry": False})
            else:
                emit({"t": "refused"})

    while True:
        fds = [master] + ([0] if stdin_open else [])
        try:
            ready, _, _ = select.select(fds, [], [], 0.5)
        except InterruptedError:
            continue

        if 0 in ready:
            chunk = os.read(0, 4096)
            if not chunk:
                stdin_open = False
            else:
                inbuf += chunk
                while b"\n" in inbuf:
                    idx = inbuf.index(b"\n")
                    cmd = bytearray(inbuf[:idx])
                    for i in range(idx + 1):
                        inbuf[i] = 0
                    del inbuf[:idx + 1]
                    try:
                        handle_command(cmd)
                    finally:
                        for i in range(len(cmd)):
                            cmd[i] = 0

        if master in ready:
            try:
                data = os.read(master, 4096)
            except OSError as e:
                if e.errno != errno.EIO:
                    raise
                data = b""
            if not data:
                break
            screen.feed(data)
            now = bool(PROMPT_RE.search(screen.line))
            if now != awaiting:
                awaiting = now
                # sudo ends the prompt line and answers a wrong password
                # with one more ("Sorry, try again.") before it asks again.
                retry = (now and lines_at_password is not None
                         and screen.lines - lines_at_password <= 2)
                emit({"t": "prompt", "on": now, "retry": retry})
        elif status is not None:
            # The command is gone and nothing more is coming, even if a stray
            # background process still holds the pty open.
            break

        if status is None:
            done, st = os.waitpid(pid, os.WNOHANG)
            if done:
                status = st

    screen.flush()
    os.close(master)
    if status is None:
        _, status = os.waitpid(pid, 0)
    code = os.waitstatus_to_exitcode(status)
    if code < 0:
        code = 128 - code
    emit({"t": "exit", "code": code})
    return code


# --------------------------------------------------------------------------


def main(argv):
    if len(argv) >= 2 and argv[0] == "search":
        emit(search(argv[1], argv[2:]))
        return 0
    if argv and argv[0] == "install":
        args = argv[1:]
        cols = 100
        if len(args) >= 2 and args[0] == "--cols":
            try:
                cols = max(40, min(300, int(args[1])))
            except ValueError:
                pass
            args = args[2:]
        if len(args) == 2:
            return install(args[0], args[1], cols)
    if argv and argv[0] == "helper":
        print(aur_helper())
        return 0
    sys.stderr.write(
        "usage: packages.py search <repo|aur> <terms...>\n"
        "       packages.py install [--cols N] <repo|aur> <package>\n"
        "       packages.py helper\n"
    )
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
