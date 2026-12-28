#!/usr/bin/env python3
"""List SF Symbols the sources name that the given macOS lacks. Usage: check-symbols.py <version>"""
import pathlib
import plistlib
import re
import sys

PLIST = "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist"


def version(text):
    return tuple(int(part) for part in text.split("."))


floor = version(sys.argv[1])
data = plistlib.loads(pathlib.Path(PLIST).read_bytes())
release = {year: systems["macOS"] for year, systems in data["year_to_release"].items()}
newer = {name: release[year] for name, year in data["symbols"].items() if version(release[year]) > floor}

root = pathlib.Path(__file__).resolve().parent.parent
found = 0
for path in sorted((root / "Tinycast").rglob("*.swift")):
    if ".generated." in path.name:
        continue
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        for literal in re.findall(r'"([a-z0-9.]+)"', line):
            if literal in newer:
                found += 1
                print(f"{path.relative_to(root)}:{number}: {literal} needs macOS {newer[literal]}")
print(f"{found} use(s) of symbols newer than macOS {sys.argv[1]}")
