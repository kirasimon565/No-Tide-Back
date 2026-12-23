#!/usr/bin/env python3
"""Verify that an Android App Bundle carries Play native symbols for Flutter.

AGP stores native symbols as ZIPs under
BUNDLE-METADATA/com.android.tools.build.debugsymbols/.  The AAB's ordinary
lib/<abi>/*.so entries are not proof that their separate symbol tables made it
into the bundle.  Inspect both levels and require a symbol entry for libapp.so
and libflutter.so for every ABI shipped with both libraries.
"""

from __future__ import annotations

import io
import re
import sys
from pathlib import Path, PurePosixPath
from zipfile import BadZipFile, ZipFile

NATIVE_LIBS = ("libapp.so", "libflutter.so")
KNOWN_ABIS = {"arm64-v8a", "armeabi-v7a", "x86", "x86_64", "riscv64"}
SYMBOL_SUFFIXES = (".sym", ".dbg")
DEBUG_SYMBOLS_MARKER = "com.android.tools.build.debugsymbols"


def abi_in_path(value: str) -> str | None:
    for component in PurePosixPath(value).parts:
        if component in KNOWN_ABIS:
            return component
    # AGP may name the per-ABI metadata archive <abi>.zip while its entries
    # contain only the library basename.
    for abi in KNOWN_ABIS:
        if value.endswith(f"/{abi}.zip") or value == f"{abi}.zip":
            return abi
    return None


def symbol_name(value: str) -> str | None:
    basename = PurePosixPath(value).name
    for library in NATIVE_LIBS:
        if any(basename == f"{library}{suffix}" for suffix in SYMBOL_SUFFIXES):
            return library
    return None


def verify(path: Path) -> int:
    if not path.is_file():
        print(f"ERROR: AAB does not exist: {path}", file=sys.stderr)
        return 1

    try:
        with ZipFile(path) as bundle:
            bundle_names = bundle.namelist()
            app_abis: set[str] = set()
            flutter_abis: set[str] = set()
            for name in bundle_names:
                match = re.search(
                    r"(?:^|/)lib/([^/]+)/(libapp|libflutter)\.so$", name
                )
                if not match:
                    continue
                abi, library = match.groups()
                if library == "libapp":
                    app_abis.add(abi)
                else:
                    flutter_abis.add(abi)

            common_abis = app_abis & flutter_abis
            if not common_abis:
                print(
                    "ERROR: AAB does not contain both libapp.so and libflutter.so "
                    "for any common ABI.",
                    file=sys.stderr,
                )
                print(f"  libapp.so ABIs: {sorted(app_abis)}", file=sys.stderr)
                print(f"  libflutter.so ABIs: {sorted(flutter_abis)}", file=sys.stderr)
                return 1

            symbols: dict[str, set[str | None]] = {
                library: set() for library in NATIVE_LIBS
            }

            def inspect_symbols(
                archive: ZipFile,
                archive_abi: str | None,
                *,
                metadata_only: bool = False,
            ) -> None:
                for entry in archive.infolist():
                    if metadata_only and DEBUG_SYMBOLS_MARKER not in entry.filename:
                        continue
                    if entry.file_size == 0:
                        continue
                    library = symbol_name(entry.filename)
                    if library is None:
                        continue
                    abi = abi_in_path(entry.filename) or archive_abi
                    symbols[library].add(abi)

            # AGP stores these either directly under BUNDLE-METADATA or in
            # per-ABI ZIPs below it. Do not mistake a .sym copied into the
            # installable base module for Play's separate symbol metadata.
            inspect_symbols(bundle, None, metadata_only=True)
            metadata_archives = [
                name
                for name in bundle_names
                if name.endswith(".zip") and DEBUG_SYMBOLS_MARKER in name
            ]
            for name in metadata_archives:
                try:
                    with ZipFile(io.BytesIO(bundle.read(name))) as metadata:
                        inspect_symbols(metadata, abi_in_path(name))
                except BadZipFile as error:
                    print(
                        f"ERROR: invalid native-symbol metadata archive {name}: {error}",
                        file=sys.stderr,
                    )
                    return 1

    except (BadZipFile, OSError) as error:
        print(f"ERROR: cannot inspect AAB {path}: {error}", file=sys.stderr)
        return 1

    verified_abis = sorted(
        abi
        for abi in common_abis
        if (abi in symbols["libapp.so"] or None in symbols["libapp.so"])
        and (abi in symbols["libflutter.so"] or None in symbols["libflutter.so"])
    )
    missing_abis = sorted(common_abis - set(verified_abis))
    if missing_abis:
        print(
            "ERROR: native symbols are missing for one or more shipped ABIs: "
            + ", ".join(missing_abis),
            file=sys.stderr,
        )
        print(f"  libapp.so symbol entries: {sorted(map(str, symbols['libapp.so']))}", file=sys.stderr)
        print(
            f"  libflutter.so symbol entries: {sorted(map(str, symbols['libflutter.so']))}",
            file=sys.stderr,
        )
        print(
            f"  checked {len(metadata_archives)} {DEBUG_SYMBOLS_MARKER} archive(s): "
            + (", ".join(metadata_archives) or "none"),
            file=sys.stderr,
        )
        return 1

    print(
        "Verified native symbols in AAB for "
        + ", ".join(verified_abis)
        + ": libapp.so and libflutter.so"
    )
    print(
        "  libapp.so: "
        + ", ".join(sorted(map(str, symbols["libapp.so"])))
    )
    print(
        "  libflutter.so: "
        + ", ".join(sorted(map(str, symbols["libflutter.so"])))
    )
    print(f"  AGP symbol metadata archives: {len(metadata_archives)}")
    return 0


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(f"Usage: {Path(argv[0]).name} <app.aab>", file=sys.stderr)
        return 2
    return verify(Path(argv[1]))


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
