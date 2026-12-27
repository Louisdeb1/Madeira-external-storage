#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes Madeira.app load MadeiraExe.framework and offer itself for Windows programs.

usage: patch_app.py <Madeira.app>      (the framework is already in Frameworks/; sign the app afterwards)
"""
import plistlib, struct, sys
from pathlib import Path

LOAD = b"@executable_path/Frameworks/MadeiraExe.framework/MadeiraExe"
LC_LOAD_DYLIB, LC_SEGMENT_64 = 0xC, 0x19


def add_load_command(path: Path) -> None:
    data = bytearray(path.read_bytes())
    magic, _, _, filetype, count, size = struct.unpack_from("<6I", data)
    if magic != 0xFEEDFACF or filetype != 2:
        sys.exit("not a 64-bit executable")
    at, first = 32, len(data)
    for _ in range(count):
        cmd, length = struct.unpack_from("<2I", data, at)
        if cmd == LC_LOAD_DYLIB:
            name = struct.unpack_from("<I", data, at + 8)[0]
            if data[at + name:at + length].rstrip(b"\0") == LOAD:
                sys.exit("already patched")
        if cmd == LC_SEGMENT_64:
            for i in range(struct.unpack_from("<I", data, at + 64)[0]):
                offset = struct.unpack_from("<I", data, at + 72 + i * 80 + 48)[0]
                if offset:
                    first = min(first, offset)
        at += length
    if at != 32 + size:
        sys.exit("load commands do not add up")
    length = (24 + len(LOAD) + 1 + 7) & ~7
    command = struct.pack("<6I", LC_LOAD_DYLIB, length, 24, 2, 0x10000, 0x10000) + LOAD
    command += b"\0" * (length - len(command))
    # Leave room for codesign, which may add a 16-byte command of its own.
    if at + length + 16 > first or any(data[at:at + length]):
        sys.exit("no room in the header")
    data[at:at + length] = command
    struct.pack_into("<2I", data, 16, count + 1, size + length)
    path.write_bytes(data)


def declare_types(path: Path) -> None:
    info = plistlib.loads(path.read_bytes())
    if info["CFBundleShortVersionString"] != "0.3.19":
        sys.exit("made for Madeira 0.3.19 (the library format was checked for that version)")
    info["CFBundleDocumentTypes"].append({
        "CFBundleTypeName": "Programme Windows", "CFBundleTypeRole": "Viewer", "LSHandlerRank": "Alternate",
        "LSItemContentTypes": ["com.microsoft.windows-executable", "com.microsoft.msi-installer", "app.madeira.windows-batch"],
    })
    info.setdefault("UTImportedTypeDeclarations", []).extend(
        {"UTTypeIdentifier": uti, "UTTypeDescription": text, "UTTypeConformsTo": conforms,
         "UTTypeTagSpecification": {"public.filename-extension": extensions}}
        for uti, text, conforms, extensions in [
            ("com.microsoft.windows-executable", "Programme Windows", ["public.data"], ["exe"]),
            ("com.microsoft.msi-installer", "Installateur Windows", ["public.data"], ["msi"]),
            ("app.madeira.windows-batch", "Script Windows", ["public.data"], ["bat", "cmd"]),
        ])
    path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))


if __name__ == "__main__":
    app = Path(sys.argv[1])
    if not (app / "Frameworks/MadeiraExe.framework/MadeiraExe").is_file():
        sys.exit("MadeiraExe.framework is missing")
    add_load_command(app / "Madeira")      # refuses a second run
    declare_types(app / "Info.plist")
    print("patched")
