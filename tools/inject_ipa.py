#!/usr/bin/env python3
"""Inject compiled antiban dylib into Free_Fire_VN_v1.135.1_Decrypted.ipa."""
import argparse
import os
import struct
import zipfile
from pathlib import Path

LC_LOAD_DYLIB = 0xC
LC_SEGMENT_64 = 0x19
MH_MAGIC_64 = 0xFEEDFACF


def patch_macho_add_dylib(data: bytes, dylib_install_name: str) -> bytes:
    buf = bytearray(data)
    magic = struct.unpack_from("<I", buf, 0)[0]
    if magic != MH_MAGIC_64:
        raise ValueError(f"Unsupported Mach-O magic: {hex(magic)}")

    ncmds, sizeofcmds = struct.unpack_from("<II", buf, 16)
    off = 32
    first_sect_off = len(buf)
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", buf, off)
        if cmd == LC_LOAD_DYLIB:
            stroff = struct.unpack_from("<I", buf, off + 8)[0]
            existing = buf[off + stroff : off + cmdsize].split(b"\x00", 1)[0].decode("utf-8", "replace")
            if existing == dylib_install_name:
                return bytes(buf)
        elif cmd == LC_SEGMENT_64:
            segname = buf[off + 8 : off + 24].split(b"\x00", 1)[0]
            nsects = struct.unpack_from("<I", buf, off + 64)[0]
            if segname == b"__TEXT" and nsects > 0:
                sect_off = struct.unpack_from("<I", buf, off + 72 + 48)[0]
                if sect_off < first_sect_off:
                    first_sect_off = sect_off
        off += cmdsize

    name_bytes = dylib_install_name.encode("utf-8") + b"\x00"
    raw_size = 24 + len(name_bytes)
    cmdsize = (raw_size + 7) & ~7
    insert_at = 32 + sizeofcmds

    if insert_at + cmdsize > first_sect_off:
        raise RuntimeError(f"Not enough Mach-O header padding ({first_sect_off - insert_at} < {cmdsize})")

    lc = bytearray(cmdsize)
    struct.pack_into("<IIIIII", lc, 0, LC_LOAD_DYLIB, cmdsize, 24, 2, 0x00010000, 0x00010000)
    lc[24 : 24 + len(name_bytes)] = name_bytes

    buf[insert_at : insert_at + cmdsize] = lc
    struct.pack_into("<II", buf, 16, ncmds + 1, sizeofcmds + cmdsize)
    return bytes(buf)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--ipa", required=True, help="Path to decrypted input .ipa")
    p.add_argument("--dylib", required=True, help="Path to compiled .dylib")
    p.add_argument("--out", required=True, help="Path to output patched .ipa")
    args = p.parse_args()

    dylib_path = Path(args.dylib)
    dylib_name = dylib_path.name
    install_name = f"@rpath/{dylib_name}"
    dylib_bytes = dylib_path.read_bytes()

    with zipfile.ZipFile(args.ipa, "r") as zin, zipfile.ZipFile(args.out, "w", compression=zipfile.ZIP_DEFLATED) as zout:
        for info in zin.infolist():
            if "/_CodeSignature/" in info.filename or info.filename.endswith("/_CodeSignature"):
                continue
            data = zin.read(info.filename)
            if info.filename == "Payload/FreeFireVN.app/FreeFireVN":
                data = patch_macho_add_dylib(data, install_name)
            zout.writestr(info, data)
        zout.writestr(f"Payload/FreeFireVN.app/Frameworks/{dylib_name}", dylib_bytes)

    print(f"Patched IPA written to {args.out} (injected {install_name})")


if __name__ == "__main__":
    main()
