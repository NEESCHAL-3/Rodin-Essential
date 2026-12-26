#!/usr/bin/env python3
"""Validate the dynamic entry points in the APK's packaged ARM64 host."""

import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from zipfile import BadZipFile, ZipFile

HOST_LIBRARY = "lib/arm64-v8a/librodin_essential_host.so"
DART_LOOKUP = re.compile(r"""['"]((?:rodin_backend|rodin_host)_\w+)['"]""")
JNI_ENTRY = re.compile(r"\bfn\s+(Java_\w+)\s*\(")


def exported_functions(symbol_table):
    exports = set()
    for line in symbol_table.splitlines():
        fields = line.split()
        if len(fields) < 8 or not fields[0].rstrip(":").isdigit():
            continue
        _, _, _, kind, binding, visibility, section, name, *_ = fields
        if (
            kind == "FUNC"
            and binding in {"GLOBAL", "WEAK"}
            and visibility in {"DEFAULT", "PROTECTED"}
            and section != "UND"
        ):
            exports.add(name.split("@", 1)[0])
    return exports


def check(apk, source_root):
    dart = {
        match
        for path in (source_root / "ui/flutter/lib").rglob("*.dart")
        for match in DART_LOOKUP.findall(path.read_text(encoding="utf-8"))
    }
    jni = {
        match
        for path in (source_root / "runtime/host-rust/src").rglob("*.rs")
        for match in JNI_ENTRY.findall(path.read_text(encoding="utf-8"))
    }
    if not dart or not jni:
        raise ValueError("Expected both Dart lookups and JNI entry points in the source tree")

    with ZipFile(apk) as package, tempfile.TemporaryDirectory() as temp:
        if package.namelist().count(HOST_LIBRARY) != 1:
            raise ValueError(f"Expected exactly one {HOST_LIBRARY} entry in the APK")
        library = Path(temp) / "host.so"
        with package.open(HOST_LIBRARY) as source, library.open("wb") as output:
            shutil.copyfileobj(source, output)
        symbols = subprocess.check_output(
            ["readelf", "--wide", "--dyn-syms", library], text=True
        )

    missing = sorted((dart | jni | {"ANativeActivity_onCreate"}) - exported_functions(symbols))
    if missing:
        raise ValueError("Missing dynamic native exports: " + ", ".join(missing))
    print(f"NATIVE_API_PARITY=PASS ({len(dart)} Dart lookups, {len(jni)} JNI methods and NativeActivity)")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/check-native-exports.py APK")
    try:
        check(sys.argv[1], Path(__file__).resolve().parents[1])
    except (OSError, ValueError, BadZipFile, subprocess.CalledProcessError) as exc:
        raise SystemExit(str(exc)) from exc
