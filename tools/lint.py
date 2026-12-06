#!/usr/bin/env python3
"""Repo checks that the compiler can't do. Run: python3 tools/lint.py [check_name ...]"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = sorted((ROOT / "Sources").glob("*.swift"))
DOCS = [ROOT / "README.md", ROOT / "README.en.md", *sorted((ROOT / "docs").glob("*.html"))]


def rel(path):
    return path.relative_to(ROOT)


def default_shortcuts():
    text = (ROOT / "Sources/Shortcuts.swift").read_text()
    return set(re.findall(r'case \.\w+: return Shortcut\(.*display: "([^"]+)"\)', text))


def check_shortcut_literals():
    errors = []
    for path in SOURCES:
        if path.name == "Shortcuts.swift":
            continue
        for n, line in enumerate(path.read_text().splitlines(), 1):
            if re.search(r"默认\s*[⌃⌥⇧⌘]+\S", line):
                errors.append(f"{rel(path)}:{n}: default shortcut written as a literal; "
                              "interpolate HotKeyAction.<action>.defaultShortcut.display (Sources/Shortcuts.swift)")
    defaults = default_shortcuts()
    for path in DOCS:
        for n, line in enumerate(path.read_text().splitlines(), 1):
            for combo in re.findall(r"[⌃⌥⇧⌘]*[⌃⌥][⌃⌥⇧⌘]*[A-Z0-9]", line):
                if combo not in defaults:
                    errors.append(f"{rel(path)}:{n}: {combo} is not a default in HotKeyAction.defaultShortcut "
                                  f"(Sources/Shortcuts.swift: {' '.join(sorted(defaults))}); update the doc to match")
    return errors


def check_support_directory():
    return [f"{rel(path)}:{n}: build app data paths from AppPaths.support (Sources/AppPaths.swift), "
            "which owns the directory and its 700 mode"
            for path in SOURCES if path.name != "AppPaths.swift"
            for n, line in enumerate(path.read_text().splitlines(), 1)
            if "applicationSupportDirectory" in line]


CHECKS = [check_shortcut_literals, check_support_directory]

if __name__ == "__main__":
    picked = [c for c in CHECKS if not sys.argv[1:] or c.__name__ in sys.argv[1:]]
    errors = [e for check in picked for e in check()]
    print("\n".join(errors) or "lint: ok")
    sys.exit(1 if errors else 0)
