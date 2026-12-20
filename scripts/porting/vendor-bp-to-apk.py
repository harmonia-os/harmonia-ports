#!/usr/bin/env python3
"""Convert LineageOS extract-utils output (Android.bp + *-vendor.mk + proprietary/)
into a Harmonia APKBUILD package, and optionally translate source HAL Android.bp
files through bp-to-meson.py.

Usage:
    vendor-bp-to-apk.py <vendor_dir> [--arch aarch64] [--pkgname vendor-xiaomi-zorn]
"""

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path


def parse_vendor_mk(mk_path: Path) -> list[tuple[str, str]]:
    """Extract (src_rel, dst_abs) pairs from PRODUCT_COPY_FILES in *-vendor.mk."""
    copies: list[tuple[str, str]] = []
    if not mk_path.is_file():
        return copies
    text = mk_path.read_text(encoding="utf-8", errors="ignore")
    # Match vendor/<v>/<d>/proprietary/<src>:<dst>
    for m in re.finditer(r"proprietary/([^\s:\\]+):([^\s\\]+)", text):
        src_rel = m.group(1)
        dst = m.group(2)
        dst = dst.replace("$(TARGET_COPY_OUT_VENDOR)", "/vendor")
        dst = dst.replace("$(TARGET_COPY_OUT_ODM)", "/odm")
        dst = dst.replace("$(TARGET_COPY_OUT_PRODUCT)", "/product")
        dst = dst.replace("$(TARGET_COPY_OUT_SYSTEM_EXT)", "/system_ext")
        dst = dst.replace("$(TARGET_COPY_OUT_SYSTEM)", "/system")
        if not dst.startswith("/"):
            dst = "/" + dst
        copies.append((src_rel, dst))
    return copies


def parse_prebuilt_bp(bp_path: Path) -> list[tuple[str, str, str]]:
    """Extract (src_rel, dst_abs, mode) from prebuilt modules in Android.bp."""
    entries: list[tuple[str, str, str]] = []
    if not bp_path.is_file():
        return entries
    text = bp_path.read_text(encoding="utf-8", errors="ignore")
    # Lightweight parser for extract-utils generated blocks
    block_re = re.compile(r"(\w+)\s*\{([^{}]*(?:\{[^{}]*\}[^{}]*)*)\}", re.S)
    for m in block_re.finditer(text):
        mod_type, body = m.group(1), m.group(2)
        if mod_type not in (
            "cc_prebuilt_library_shared",
            "cc_prebuilt_binary",
            "prebuilt_etc",
            "prebuilt_etc_xml",
            "prebuilt_firmware",
        ):
            continue
        name_m = re.search(r'name\s*:\s*"([^"]+)"', body)
        if not name_m:
            continue
        name = name_m.group(1)
        src_m = re.search(r'srcs\s*:\s*\[\s*"([^"]+)"\s*\]', body)
        if not src_m:
            src_m = re.search(r'src\s*:\s*"([^"]+)"', body)
        if not src_m:
            continue
        src = src_m.group(1)
        if src.startswith("proprietary/"):
            src = src[len("proprietary/"):]

        part = "/vendor"
        if re.search(r"device_specific\s*:\s*true", body):
            part = "/odm"
        elif re.search(r"system_ext_specific\s*:\s*true", body):
            part = "/system_ext"
        elif re.search(r"product_specific\s*:\s*true", body):
            part = "/product"

        sub_m = re.search(r'(?:relative_install_path|sub_dir)\s*:\s*"([^"]+)"', body)
        sub = sub_m.group(1).strip("/") if sub_m else ""

        if mod_type == "cc_prebuilt_library_shared":
            base_dir = f"{part}/lib64"
            fname = f"{name}.so" if not name.endswith(".so") else name
            mode = "755"
        elif mod_type == "cc_prebuilt_binary":
            base_dir = f"{part}/bin"
            fname = name
            mode = "755"
        elif mod_type == "prebuilt_firmware":
            base_dir = f"{part}/firmware"
            fname = os.path.basename(src)
            mode = "644"
        else:
            base_dir = f"{part}/etc"
            fname = os.path.basename(src)
            mode = "644"

        dst = f"{base_dir}/{sub}/{fname}" if sub else f"{base_dir}/{fname}"
        entries.append((src, dst, mode))
    return entries


def scan_proprietary_tree(prop_dir: Path) -> list[tuple[str, str, str]]:
    """Fallback: walk proprietary/{vendor,odm,product,system_ext,system}/ directly."""
    entries: list[tuple[str, str, str]] = []
    if not prop_dir.is_dir():
        return entries
    for root, _, files in os.walk(prop_dir):
        for f in sorted(files):
            full = Path(root) / f
            rel = full.relative_to(prop_dir).as_posix()
            dst = "/" + rel
            mode = "755" if (os.access(full, os.X_OK) or f.endswith(".so") or "/bin/" in dst) else "644"
            entries.append((rel, dst, mode))
    return entries


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate APKBUILD from extract-utils vendor tree")
    ap.add_argument("vendor_dir", help="Path to vendor/<vendor>/<device>")
    ap.add_argument("--arch", default="aarch64", help="Target architecture (default: aarch64)")
    ap.add_argument("--pkgname", default="", help="Override APKBUILD pkgname")
    ap.add_argument("--hal-bp", action="append", default=[], help="Optional source HAL Android.bp to translate via bp-to-meson.py")
    args = ap.parse_args()

    vdir = Path(args.vendor_dir).resolve()
    if not vdir.is_dir():
        print(f"error: {vdir} is not a directory", file=sys.stderr)
        return 1

    device = vdir.name
    vendor = vdir.parent.name
    pkgname = args.pkgname or f"vendor-{vendor}-{device}"

    # Collect blob install list from Android.bp + *-vendor.mk, deduplicated by dst.
    seen: dict[str, tuple[str, str]] = {}
    for src, dst, mode in parse_prebuilt_bp(vdir / "Android.bp"):
        seen[dst] = (src, mode)
    for mk in sorted(vdir.glob("*-vendor.mk")):
        for src, dst in parse_vendor_mk(mk):
            if dst not in seen:
                mode = "755" if (dst.endswith(".so") or "/bin/" in dst) else "644"
                seen[dst] = (src, mode)
    # Also pick up any files under proprietary/ not already listed.
    for src, dst, mode in scan_proprietary_tree(vdir / "proprietary"):
        if dst not in seen:
            seen[dst] = (src, mode)

    # Optionally delegate source HAL Android.bp files to bp-to-meson.py
    script_dir = Path(__file__).resolve().parent
    bp_to_meson = script_dir / "bp-to-meson.py"
    for hal_bp in args.hal_bp:
        hal_path = Path(hal_bp).resolve()
        if hal_path.is_file() and bp_to_meson.is_file():
            out_meson = vdir / f"{hal_path.parent.name}.meson"
            subprocess.run(
                [sys.executable, str(bp_to_meson), str(hal_path), "-o", str(out_meson)],
                check=False,
            )

    lines = [
        f"# Auto-generated by vendor-bp-to-apk.py from {vendor}/{device}",
        f"pkgname={pkgname}",
        "pkgver=0.1",
        "pkgrel=0",
        f'pkgdesc="Proprietary vendor blobs for {vendor}/{device}"',
        f'url="https://github.com/harmonia-os/vendor_{vendor}_{device}"',
        f'arch="{args.arch}"',
        'license="custom"',
        'options="!check !strip"',
        'source=""',
        'builddir="$srcdir"',
        "",
        "package() {",
        f'\tlocal prop="{vdir}/proprietary"',
        '\tmkdir -p "$pkgdir/vendor"',
    ]

    for dst in sorted(seen):
        src, mode = seen[dst]
        lines.append(f'\t[ -f "$prop/{src}" ] && install -Dm{mode} "$prop/{src}" "$pkgdir{dst}" || true')

    lines.append("}")
    lines.append("")

    out_apkbuild = vdir / "APKBUILD"
    out_apkbuild.write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {out_apkbuild} ({len(seen)} proprietary entries)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
