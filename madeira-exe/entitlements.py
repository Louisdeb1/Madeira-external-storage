#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Prints the entitlements inside a Mach-O file's signature, as they are. Madeira's IPA carries a signature that
codesign calls invalid and does not read; sideloading apps read the entitlements from it all the same.

usage: entitlements.py <Mach-O file>     (exit 3: there are none)
"""
import struct, sys


def entitlements(path):
    data = open(path, "rb").read()
    if struct.unpack_from("<I", data)[0] != 0xFEEDFACF:
        sys.exit("not a thin 64-bit Mach-O file")
    at = 32
    for _ in range(struct.unpack_from("<I", data, 16)[0]):
        cmd, size, offset = struct.unpack_from("<3I", data, at)
        if cmd == 0x1D:  # LC_CODE_SIGNATURE
            magic, _, count = struct.unpack_from(">3I", data, offset)
            if magic != 0xFADE0CC0:
                return None
            for i in range(count):
                blob = offset + struct.unpack_from(">2I", data, offset + 12 + i * 8)[1]
                kind, length = struct.unpack_from(">2I", data, blob)
                if kind == 0xFADE7171:
                    return data[blob + 8:blob + length]
            return None
        at += size


if __name__ == "__main__":
    found = entitlements(sys.argv[1])
    if not found:
        sys.exit(3)
    sys.stdout.buffer.write(found)
