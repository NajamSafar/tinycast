#!/usr/bin/env python3
"""List every system symbol an app imports that the running macOS lacks.

Usage: check-imports.py <path to .app>

dyld stops at the first missing symbol, and the SDK sometimes marks one as available on a macOS
that never shipped it, so neither the compiler nor a crash report gives the whole list. A strong
import that is missing stops the app from launching; a weak one must sit behind `#available`.
"""

import ctypes
import pathlib
import re
import subprocess
import sys

MAGIC = {b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe"}
IMPORT = re.compile(r"\(undefined\) (weak )?external (\S+) \(from ([^)]+)\)")


def run(*command):
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


def is_binary(path):
    if path.is_symlink() or not path.is_file():
        return False
    with path.open("rb") as file:
        return file.read(4) in MAGIC


app = pathlib.Path(sys.argv[1])
strong = checked = 0
for binary in filter(is_binary, sorted(app.rglob("*"))):
    libraries = {}
    for line in run("otool", "-L", str(binary)).splitlines()[1:]:
        path = line.strip().split(" (")[0]
        if path.startswith(("/usr/lib/", "/System/")):
            libraries[pathlib.Path(path).name.split(".")[0]] = path
    loaded = {}
    for weak, symbol, source in IMPORT.findall(run("nm", "-um", "-arch", "arm64", str(binary))):
        path = libraries.get(source.split(".")[0])
        if path is None:
            continue
        checked += 1
        if path not in loaded:
            try:
                loaded[path] = ctypes.CDLL(path)
            except OSError:
                loaded[path] = None
        library = loaded[path]
        if library is not None and hasattr(library, symbol.removeprefix("_")):
            continue
        strong += not weak
        print(f"{'weak  ' if weak else 'STRONG'} {binary.name}: {symbol} from {path}")

print(f"checked {checked} imports, {strong} strong ones missing")
if strong or not checked:
    sys.exit("::error::The app cannot launch on this macOS")
