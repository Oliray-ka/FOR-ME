#!/usr/bin/env python3
"""Apply the Mayonnaise Russian localization overlay to a clean upstream checkout."""
from pathlib import Path
import argparse
import shutil
import sys

OVERLAY = Path(__file__).resolve().parents[1]


def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text(encoding="utf-8")
    if new in text:
        return
    if text.count(old) != 1:
        raise SystemExit(f"Expected source fragment was not found exactly once: {path}: {old!r}")
    path.write_text(text.replace(old, new), encoding="utf-8")


def add_include(path: Path) -> None:
    text = path.read_text(encoding="utf-8")
    include = '#include "mayonnaise/i18n.hpp"'
    if include in text:
        return
    lines = text.splitlines(keepends=True)
    index = next((i + 1 for i, line in enumerate(lines) if line.startswith("#include ")), None)
    if index is None:
        raise SystemExit(f"Could not find the include block: {path}")
    lines.insert(index, include + "\n")
    path.write_text("".join(lines), encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description="Apply the Mayonnaise Russian localization overlay")
    parser.add_argument("root", nargs="?", default=".", help="root of the Mayonnaise checkout")
    root = Path(parser.parse_args().root).resolve()

    if not (root / "CMakeLists.txt").is_file() or not (root / "src/CMakeLists.txt").is_file():
        raise SystemExit("Pass the root directory of the egely1337/mayonnaise repository.")

    for rel in ("include/mayonnaise/i18n.hpp", "src/core/i18n.cpp"):
        target = root / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.exists():
            shutil.copy2(OVERLAY / rel, target)

    cmake = root / "src/CMakeLists.txt"
    replace_once(cmake, "  core/event_dispatcher.cpp\n",
                 "  core/event_dispatcher.cpp\n  core/i18n.cpp\n")

    patches = {
        "src/widgets/label.cpp": [
            (": m_text(std::move(text)) {}", ": m_text(tr(text)) {}"),
            ("    m_text = std::move(text);", "    m_text = tr(text);"),
        ],
        "src/widgets/button.cpp": [
            (": m_title(std::move(title)) {}", ": m_title(tr(title)) {}"),
            ("    m_title = std::move(title);", "    m_title = tr(title);"),
        ],
        "src/widgets/text_field.cpp": [
            (": m_placeholder(std::move(placeholder)) {", ": m_placeholder(tr(placeholder)) {"),
            ("    m_placeholder = std::move(p);", "    m_placeholder = tr(p);"),
        ],
    }

    for rel, replacements in patches.items():
        path = root / rel
        if not path.is_file():
            raise SystemExit(f"Upstream file not found: {rel}")
        for old, new in replacements:
            text = path.read_text(encoding="utf-8")
            if new in text:
                continue
            if old not in text:
                raise SystemExit(f"The upstream revision differs; refusing to apply this patch: {rel}")
            path.write_text(text.replace(old, new), encoding="utf-8")
        add_include(path)

    print("Russian localization overlay applied.")
    print("Run an application with MAYO_LANGUAGE=ru to test the translation.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
