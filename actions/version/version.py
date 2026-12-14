#!/usr/bin/env python3
"""Reads, checks, bumps, and writes a project's version in every file that holds it.

The files are given as lines of "<path> [<kind>]", one file per line; the first file is the
source of truth for the current version. Kinds:

  toml:<table>.<key>   a string key in a TOML table, such as toml:project.version
  cargo                Cargo.toml: [workspace.package] version, else [package] version
  cargo-lock           Cargo.lock: the workspace's own crates (entries without a source)
                       that are at the current version
  json:<a>.<b>         a string field of a JSON file, such as json:version
  plist[:<Key>]        a property list's <string> for Key; without one, both
                       CFBundleShortVersionString and CFBundleVersion. Apple allows only
                       numbers there, so for a pre-release (1.2.0-rc.1) those two keys
                       hold its numbers alone (1.2.0)
  regex:<pattern>      every match of a Python regular expression with one group, the version

Without a kind, it follows from the file name: Cargo.toml (cargo), Cargo.lock (cargo-lock),
pyproject.toml (toml:project.version), *.json (json:version), and *.plist (plist).
Blank lines and lines starting with # are skipped. Paths are relative to the current folder
and can't hold spaces.

  version.py --files "$FILES" current            print the version in the first file
  version.py --files "$FILES" check [--expect V] check every file holds it (or V)
  version.py --files "$FILES" next --bump patch|minor|major|none [--version V]
  version.py --files "$FILES" set V              write V into every file

Rewrites change only the version text, keeping each file's formatting.
"""
import argparse
import json
import os
import re
import sys

# Apple's bundle versions are up to three numbers; a pre-release suffix is left out of them.
APPLE_VERSION_KEYS = ("CFBundleShortVersionString", "CFBundleVersion")
SEMVER = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z.-]+))?$")


class Problem(Exception):
    pass


# --- Version arithmetic ---------------------------------------------------------------

def parse(version):
    match = SEMVER.match(version)
    if not match:
        raise Problem(f"'{version}' isn't a version like 1.2.3 or 1.2.3-rc.1")
    major, minor, patch, pre = match.groups()
    return int(major), int(minor), int(patch), pre


def pre_key(pre):
    # SemVer precedence: a release is newer than its pre-releases; identifiers compare
    # numerically when both are numbers, otherwise as text, and numbers sort first.
    if pre is None:
        return (1,)
    parts = []
    for part in pre.split("."):
        parts.append((0, int(part), "") if part.isdigit() else (1, 0, part))
    return (0, parts)


def numbers(version):
    major, minor, patch, _ = parse(version)
    return f"{major}.{minor}.{patch}"


def compare(a, b):
    pa, pb = parse(a), parse(b)
    ka = (pa[:3], pre_key(pa[3]))
    kb = (pb[:3], pre_key(pb[3]))
    return (ka > kb) - (ka < kb)


def bump(current, part):
    major, minor, patch, pre = parse(current)
    if part == "patch":
        return f"{major}.{minor}.{patch}" if pre else f"{major}.{minor}.{patch + 1}"
    if part == "minor":
        if pre and patch == 0:
            return f"{major}.{minor}.0"
        return f"{major}.{minor + 1}.0"
    if part == "major":
        if pre and minor == 0 and patch == 0:
            return f"{major}.0.0"
        return f"{major + 1}.0.0"
    raise Problem(f"bump is '{part}'; use patch, minor, major, or none")


# --- Locating the version in each kind of file ----------------------------------------
# Each locator returns the spans (start, end) of the version text in the file's content.

def toml_spans(text, table, key):
    spans = []
    current = ""
    header = re.compile(r"^\s*\[([^\[\]]+)\]\s*(?:#.*)?$")
    array_header = re.compile(r"^\s*\[\[")
    assignment = re.compile(r'^\s*' + re.escape(key) + r'\s*=\s*"([^"]*)"')
    offset = 0
    for line in text.splitlines(keepends=True):
        if array_header.match(line):
            current = None
        else:
            found = header.match(line)
            if found:
                current = ".".join(part.strip().strip('"') for part in found.group(1).split("."))
            elif current == table:
                found = assignment.match(line)
                if found:
                    spans.append((offset + found.start(1), offset + found.end(1)))
        offset += len(line)
    return spans


def cargo_spans(text):
    spans = toml_spans(text, "workspace.package", "version")
    return spans or toml_spans(text, "package", "version")


def cargo_lock_spans(text, current):
    # Entries are [[package]] blocks; the workspace's own crates have no source line.
    spans = []
    for block in re.finditer(r"(?ms)^\[\[package\]\]\n(.*?)(?=^\[\[|\Z)", text):
        body = block.group(1)
        if re.search(r"(?m)^source = ", body):
            continue
        found = re.search(r'(?m)^version = "([^"]*)"', body)
        if found and found.group(1) == current:
            start = block.start(1) + found.start(1)
            spans.append((start, start + len(found.group(1))))
    return spans


class JsonScanner:
    """Finds where the string at a path of object keys sits in JSON text."""

    def __init__(self, text):
        self.text = text
        self.i = 0

    def fail(self, what):
        raise Problem(f"isn't valid JSON ({what} at character {self.i})")

    def space(self):
        while self.i < len(self.text) and self.text[self.i] in " \t\r\n":
            self.i += 1

    def string(self):
        if self.text[self.i] != '"':
            self.fail("expected a string")
        start = self.i + 1
        self.i += 1
        while self.i < len(self.text):
            char = self.text[self.i]
            if char == "\\":
                self.i += 2
                continue
            if char == '"':
                self.i += 1
                return start, self.i - 1
            self.i += 1
        self.fail("an unterminated string")

    def value(self, path, want, found):
        self.space()
        if self.i >= len(self.text):
            self.fail("unexpected end")
        char = self.text[self.i]
        if char == "{":
            self.i += 1
            self.space()
            if self.text[self.i] == "}":
                self.i += 1
                return
            while True:
                self.space()
                start, end = self.string()
                key = json.loads('"' + self.text[start:end] + '"')
                self.space()
                if self.text[self.i] != ":":
                    self.fail("expected a colon")
                self.i += 1
                self.value(path + [key], want, found)
                self.space()
                if self.text[self.i] == ",":
                    self.i += 1
                    continue
                if self.text[self.i] == "}":
                    self.i += 1
                    return
                self.fail("expected , or }")
        elif char == "[":
            self.i += 1
            self.space()
            if self.text[self.i] == "]":
                self.i += 1
                return
            index = 0
            while True:
                self.value(path + [index], want, found)
                index += 1
                self.space()
                if self.text[self.i] == ",":
                    self.i += 1
                    continue
                if self.text[self.i] == "]":
                    self.i += 1
                    return
                self.fail("expected , or ]")
        elif char == '"':
            start, end = self.string()
            if path == want:
                found.append((start, end))
        else:
            literal = re.compile(r"-?[0-9.eE+-]+|true|false|null").match(self.text, self.i)
            if not literal:
                self.fail("unexpected text")
            if path == want:
                raise Problem(f"has {'.'.join(map(str, want))} as {literal.group(0)}, not a string")
            self.i = literal.end()

    def spans(self, want):
        found = []
        self.value([], want, found)
        return found


def json_spans(text, dotted):
    return JsonScanner(text).spans(dotted.split("."))


def plist_spans(text, key):
    keys = [key] if key else list(APPLE_VERSION_KEYS)
    spans = []
    for name in keys:
        pattern = r"<key>" + re.escape(name) + r"</key>\s*<string>([^<]*)</string>"
        found = list(re.finditer(pattern, text))
        if not found:
            raise Problem(f"has no <key>{name}</key> with a <string>")
        spans.extend((m.start(1), m.end(1)) for m in found)
    return spans


def regex_spans(text, pattern):
    try:
        compiled = re.compile(pattern, re.MULTILINE)
    except re.error as error:
        raise Problem(f"has a bad pattern: {error}")
    if compiled.groups != 1:
        raise Problem(f"needs a pattern with exactly one group, the version: {pattern}")
    return [(m.start(1), m.end(1)) for m in compiled.finditer(text)]


# --- Version files --------------------------------------------------------------------

class VersionFile:
    def __init__(self, line):
        parts = line.split(None, 1)
        self.path = parts[0]
        self.kind = parts[1].strip() if len(parts) > 1 else self.default_kind()
        name, _, arg = self.kind.partition(":")
        if name not in ("toml", "cargo", "cargo-lock", "json", "plist", "regex"):
            raise Problem(f"{self.path}: unknown kind '{self.kind}'")
        if name in ("toml", "json", "regex") and not arg:
            raise Problem(f"{self.path}: {name} needs an argument, such as {name}:{'project.version' if name == 'toml' else 'version' if name == 'json' else 'pattern'}")
        if name == "toml" and "." not in arg:
            raise Problem(f"{self.path}: toml needs <table>.<key>, such as toml:project.version")
        self.name, self.arg = name, arg

    def default_kind(self):
        base = os.path.basename(self.path)
        if base == "Cargo.toml":
            return "cargo"
        if base == "Cargo.lock":
            return "cargo-lock"
        if base == "pyproject.toml":
            return "toml:project.version"
        if base.endswith(".json"):
            return "json:version"
        if base.endswith(".plist"):
            return "plist"
        raise Problem(f"{self.path}: say how it holds the version, such as '{self.path} regex:^version = \"(.*)\"$'")

    def written(self, version):
        """The version as this file holds it."""
        if self.name == "plist" and (not self.arg or self.arg in APPLE_VERSION_KEYS):
            return numbers(version)
        return version

    def read(self):
        try:
            with open(self.path, encoding="utf-8", newline="") as handle:
                return handle.read()
        except OSError as error:
            raise Problem(f"{self.path}: {error.strerror}")

    def spans(self, text, current=None):
        try:
            if self.name == "toml":
                table, _, key = self.arg.rpartition(".")
                return toml_spans(text, table, key)
            if self.name == "cargo":
                return cargo_spans(text)
            if self.name == "cargo-lock":
                return cargo_lock_spans(text, current)
            if self.name == "json":
                return json_spans(text, self.arg)
            if self.name == "plist":
                return plist_spans(text, self.arg)
            return regex_spans(text, self.arg)
        except Problem as problem:
            raise Problem(f"{self.path} {problem}")

    def versions(self, current=None):
        text = self.read()
        spans = self.spans(text, current)
        if not spans:
            if self.name == "cargo-lock":
                raise Problem(f"{self.path} has no workspace crate at version {current}")
            raise Problem(f"{self.path} holds no version where {self.kind} looks")
        return text, spans, sorted({text[a:b] for a, b in spans})

    def write(self, current, version):
        text, spans, _ = self.versions(current)
        for start, end in sorted(spans, reverse=True):
            text = text[:start] + self.written(version) + text[end:]
        with open(self.path, "w", encoding="utf-8", newline="") as handle:
            handle.write(text)


def load(spec):
    files = []
    for line in spec.splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            files.append(VersionFile(line))
    if not files:
        raise Problem("no version files were given")
    return files


def current_version(files):
    # The first file is the source of truth; Cargo.lock can't be, since it needs the version.
    first = files[0]
    if first.name == "cargo-lock":
        raise Problem("the first version file can't be Cargo.lock; list Cargo.toml first")
    _, _, found = first.versions()
    if len(found) != 1:
        raise Problem(f"{first.path} holds more than one version: {', '.join(found)}")
    parse(found[0])
    return found[0]


def check(files, expect=None):
    current = current_version(files)
    want = expect or current
    problems = []
    for item in files:
        _, _, found = item.versions(want if item.name == "cargo-lock" else None)
        expected = item.written(want)
        wrong = [v for v in found if v != expected]
        if wrong:
            problems.append(f"{item.path} holds {', '.join(wrong)}, not {expected}")
    if problems:
        raise Problem("the version files disagree:\n  " + "\n  ".join(problems))
    return want


def main():
    parser = argparse.ArgumentParser(description="Read, check, bump, and write a project's version.")
    parser.add_argument("--files", default=os.environ.get("SHIP_VERSION_FILES", ""),
                        help="version files, one '<path> [<kind>]' per line")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("current")
    checking = commands.add_parser("check")
    checking.add_argument("--expect")
    nexting = commands.add_parser("next")
    nexting.add_argument("--bump", default="none")
    nexting.add_argument("--version", default="")
    setting = commands.add_parser("set")
    setting.add_argument("version")
    args = parser.parse_args()

    try:
        files = load(args.files)
        if args.command == "current":
            print(current_version(files))
        elif args.command == "check":
            if args.expect:
                parse(args.expect)
            print(check(files, args.expect))
        elif args.command == "next":
            current = check(files)
            if args.version:
                version = args.version[1:] if args.version.startswith("v") else args.version
                parse(version)
                if compare(version, current) < 0:
                    raise Problem(f"{version} is older than the current version, {current}")
            elif args.bump in ("", "none"):
                version = current
            else:
                version = bump(current, args.bump)
            print(version)
        elif args.command == "set":
            version = args.version[1:] if args.version.startswith("v") else args.version
            parse(version)
            current = check(files)
            if version != current:
                for item in files:
                    item.write(current, version)
            check(files, version)
            print(version)
    except Problem as problem:
        print(f"error: {problem}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
