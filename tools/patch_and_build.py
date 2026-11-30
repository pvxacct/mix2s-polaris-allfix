#!/usr/bin/env python3
"""Patch the stock polaris Bluetooth library and build the KernelSU module ZIP."""

from __future__ import annotations

import argparse
import hashlib
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
MODULE_SRC = ROOT / "module"
SCRIPTS_SRC = ROOT / "scripts"
LIB_REL = Path("system/system_ext/lib64/libbluetooth_qti.so")
HELPERS = ("validate-polaris.sh", "recover-polaris.sh")
ZIP_TIME = (2024, 1, 1, 0, 0, 0)

ORIGINAL_SIZE = 6_972_024
ORIGINAL_SHA256 = "3ef6ba34b3e73b4b0d1304590ffd43712a7840e826bf7ab502a3af9c02a91b7c"
PATCHED_SHA256 = "7427858416d02420ad939eb16625368cedbfb4538abc0fc0674db8b0a8e1c4a6"

PATCHES = (
    (
        0x5A7FD4,
        bytes.fromhex("f3 03 00 2a"),
        bytes.fromhex("33 00 80 52"),
        "timer clock selection: mov w19, w0 -> mov w19, #1",
    ),
    (
        0x5A8024,
        bytes.fromhex("21 00 80 52 37"),
        bytes.fromhex("ff 13 00 b9 01"),
        "scheduler policy/priority: SCHED_FIFO/1 -> SCHED_OTHER/0",
    ),
    (
        0x5A8038,
        bytes.fromhex("f7"),
        bytes.fromhex("ff"),
        "sched_priority field: mov value -> zero",
    ),
)

REQUIRED_ENTRIES = {
    "module.prop",
    "customize.sh",
    "post-fs-data.sh",
    "service.sh",
    "sepolicy.rule",
    *HELPERS,
    LIB_REL.as_posix(),
}


def fail(message: str) -> None:
    print(f"ERROR: {message}", file=sys.stderr)
    raise SystemExit(1)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def module_properties(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip()
    return values


def patch_library(stock_lib: Path) -> bytes:
    if not stock_lib.is_file():
        fail(f"stock library not found: {stock_lib}")

    source = stock_lib.read_bytes()
    if len(source) != ORIGINAL_SIZE:
        fail(
            f"unexpected source size {len(source)} (expected {ORIGINAL_SIZE}); "
            "this is not the tested HyperOS library"
        )

    source_hash = sha256_bytes(source)
    if source_hash != ORIGINAL_SHA256:
        fail(
            f"unexpected source SHA-256 {source_hash}\n"
            f"expected {ORIGINAL_SHA256}\n"
            "Refusing to patch an unidentified vendor binary."
        )

    patched = bytearray(source)
    for offset, old, new, description in PATCHES:
        if len(old) != len(new):
            fail(f"internal patch length mismatch at 0x{offset:x}")
        current = bytes(patched[offset : offset + len(old)])
        if current != old:
            fail(
                f"source bytes differ at 0x{offset:x}: got {current.hex()} "
                f"expected {old.hex()} ({description})"
            )
        patched[offset : offset + len(new)] = new

    output = bytes(patched)
    output_hash = sha256_bytes(output)
    if output_hash != PATCHED_SHA256:
        fail(
            f"patched SHA-256 {output_hash} does not match expected "
            f"{PATCHED_SHA256}"
        )
    return output


def write_module_zip(staging: Path, destination: Path) -> list[str]:
    files = sorted(path for path in staging.rglob("*") if path.is_file())
    names = [path.relative_to(staging).as_posix() for path in files]

    missing = REQUIRED_ENTRIES.difference(names)
    if missing:
        fail(f"staging is missing required entries: {sorted(missing)}")

    unexpected_so = [
        name for name in names if name.endswith(".so") and name != LIB_REL.as_posix()
    ]
    if unexpected_so:
        fail(f"unexpected native libraries in module: {unexpected_so}")

    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists():
        destination.unlink()

    with zipfile.ZipFile(
        destination, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9
    ) as archive:
        for path, name in zip(files, names):
            info = zipfile.ZipInfo(name, date_time=ZIP_TIME)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, path.read_bytes())

    with zipfile.ZipFile(destination, "r") as archive:
        entries = sorted(archive.namelist())
        for name in entries:
            parts = name.split("/")
            if name.startswith("/") or ".." in parts or ".git" in parts:
                fail(f"unsafe ZIP entry: {name}")

    if set(entries) != REQUIRED_ENTRIES:
        fail(
            "ZIP contents do not match the expected module layout: "
            f"{sorted(set(entries).symmetric_difference(REQUIRED_ENTRIES))}"
        )
    return entries


def build(stock_lib: Path, output_dir: Path, keep_staging: bool) -> Path:
    module_prop = MODULE_SRC / "module.prop"
    if not module_prop.is_file():
        fail(f"missing module metadata: {module_prop}")

    props = module_properties(module_prop)
    module_id = props.get("id", "")
    version = props.get("version", "")
    if not module_id or not version:
        fail("module.prop must define both id and version")
    if module_id != "polaris-allfix":
        fail(f"unexpected module id: {module_id!r}")

    forbidden_suffixes = {".apk", ".br", ".gz", ".img", ".so", ".zip"}
    for path in MODULE_SRC.rglob("*"):
        if path.is_file() and path.suffix.lower() in forbidden_suffixes:
            fail(f"binary/archive must not be committed under module/: {path}")

    patched = patch_library(stock_lib)

    build_root = ROOT / "build"
    build_root.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix="polaris-allfix-", dir=build_root))
    try:
        shutil.copytree(MODULE_SRC, staging, dirs_exist_ok=True)
        for helper in HELPERS:
            source = SCRIPTS_SRC / helper
            if not source.is_file():
                fail(f"missing helper script: {source}")
            shutil.copy2(source, staging / helper)

        target = staging / LIB_REL
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(patched)
        actual = sha256_file(target)
        if actual != PATCHED_SHA256:
            fail(f"staged library hash mismatch: {actual}")

        output = output_dir / f"{module_id}-{version}.zip"
        write_module_zip(staging, output)
    finally:
        if keep_staging:
            print(f"staging kept: {staging}")
        else:
            shutil.rmtree(staging, ignore_errors=True)

    print(f"source:  {stock_lib}")
    print(f"source SHA-256:  {ORIGINAL_SHA256}")
    print(f"patched SHA-256: {PATCHED_SHA256}")
    print(f"output:  {destination_display(output)}")
    print(f"size:    {output.stat().st_size} bytes")
    print(f"ZIP SHA-256: {sha256_file(output)}")
    return output


def destination_display(path: Path) -> str:
    try:
        return str(path.relative_to(ROOT))
    except ValueError:
        return str(path)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--stock-lib",
        required=True,
        type=Path,
        help="path to the untouched HyperOS system_ext/lib64/libbluetooth_qti.so",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=ROOT / "dist",
        help="directory for the module ZIP (default: dist/)",
    )
    parser.add_argument(
        "--keep-staging",
        action="store_true",
        help="keep the temporary staging directory for inspection",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    build(
        stock_lib=args.stock_lib.resolve(),
        output_dir=args.output_dir.resolve(),
        keep_staging=args.keep_staging,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
