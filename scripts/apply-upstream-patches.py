#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""
Resilient, idempotent upstream OpenWrt patcher for Tenda AC10 (rtl819x / rtl8197f).

Unlike a single monolithic `git apply`, each upstream integration is checked and
applied independently so monthly upstream OpenWrt snapshot builds survive minor
context drift (e.g. PKG_MAINTAINER edits or upstream fixes like netifd/utils.uc)
while STILL failing loudly if a required hook cannot be verified.
"""

from pathlib import Path
import re
import sys


def fail(msg: str) -> None:
    print(f"FATAL [upstream-patch]: {msg}", file=sys.stderr)
    sys.exit(1)


def patch_include_package_mk(root: Path) -> None:
    p = root / "include/package.mk"
    text = p.read_text(encoding="utf-8")
    marker = "$(TOPDIR)/feeds-patches/$(PKG_NAME)"
    if marker in text:
        print("  [OK] include/package.mk: feeds-patches hook already present")
        return

    anchor = "include $(INCLUDE_DIR)/quilt.mk"
    if anchor not in text:
        fail(f"Could not find anchor {anchor!r} in {p}")

    addition = (
        "# Tenda AC10 / RTL819x: allow patching pinned/upstream feed packages\n"
        "# from $(TOPDIR)/feeds-patches/<PKG_NAME>/*.patch without mutating feed checkouts.\n"
        "ifneq ($(wildcard $(TOPDIR)/feeds-patches/$(PKG_NAME)/*.patch),)\n"
        "  PATCH_DIR:=$(TOPDIR)/feeds-patches/$(PKG_NAME)\n"
        "  PKG_FILE_DEPENDS += $(TOPDIR)/feeds-patches/$(PKG_NAME)\n"
        "endif\n\n"
    )
    p.write_text(text.replace(anchor, addition + anchor, 1), encoding="utf-8")
    print("  [PATCHED] include/package.mk: added feeds-patches hook")


def patch_netifd_utils_uc(root: Path) -> None:
    p = root / "package/network/config/netifd/files/lib/netifd/utils.uc"
    text = p.read_text(encoding="utf-8")

    # Upstream fixed the EOF infinite-loop bug in late 2026:
    if 'while ((line = f.read("line")) != null)' in text or "if (!length(line))" in text:
        print("  [OK] netifd/utils.uc: EOF handler_load fix already present upstream")
        return

    old_block = '\t\twhile (!f.error()) {\n\t\t\tlet data = trim(f.read("line"));'
    new_block = (
        "\t\tfor (;;) {\n"
        '\t\t\tlet line = f.read("line");\n'
        "\t\t\tif (!length(line))\n"
        "\t\t\t\tbreak;\n"
        "\t\t\tlet data = trim(line);"
    )
    if old_block not in text:
        fail(f"Unexpected handler_load() implementation in {p}; manual review required")

    p.write_text(text.replace(old_block, new_block, 1), encoding="utf-8")
    print("  [PATCHED] netifd/utils.uc: fixed EOF loop in handler_load()")


def patch_iwinfo_makefile(root: Path) -> None:
    p = root / "package/network/utils/iwinfo/Makefile"
    text = p.read_text(encoding="utf-8")
    changed = False

    # 1. PKG_CONFIG_DEPENDS
    if "CONFIG_TARGET_rtl819x" not in text:
        new_text, count = re.subn(
            r"^(PKG_CONFIG_DEPENDS:=[^\n]+)$",
            r"\1 CONFIG_TARGET_rtl819x",
            text,
            count=1,
            flags=re.MULTILINE,
        )
        if count != 1:
            fail(f"Could not patch PKG_CONFIG_DEPENDS in {p}")
        text = new_text
        changed = True

    # 2. BACKENDS="nl80211" -> add wext backend for rtl819x
    if "$(if $(CONFIG_TARGET_rtl819x), wext)" not in text:
        new_text, count = re.subn(
            r'^(\s*BACKENDS="nl80211)"(\s*\\?)$',
            r'\1$(if $(CONFIG_TARGET_rtl819x), wext)"\2',
            text,
            count=1,
            flags=re.MULTILINE,
        )
        if count != 1:
            fail(f"Could not patch BACKENDS in {p}")
        text = new_text
        changed = True

    if changed:
        p.write_text(text, encoding="utf-8")
        print("  [PATCHED] iwinfo/Makefile: enabled wext backend for CONFIG_TARGET_rtl819x")
    else:
        print("  [OK] iwinfo/Makefile: rtl819x wext backend already enabled")


def patch_tools_makefile(root: Path) -> None:
    p = root / "tools/Makefile"
    text = p.read_text(encoding="utf-8")
    if re.search(r"^\s*tools-y\s*\+=\s*cvimg\b", text, re.MULTILINE):
        print("  [OK] tools/Makefile: cvimg already registered")
        return

    anchor = "tools-y += patch-image\n"
    if anchor not in text:
        fail(f"Could not find anchor {anchor!r} in {p}")

    p.write_text(text.replace(anchor, anchor + "tools-y += cvimg\n", 1), encoding="utf-8")
    print("  [PATCHED] tools/Makefile: registered host tool cvimg")


def patch_include_feeds_mk(root: Path) -> None:
    p = root / "include/feeds.mk"
    text = p.read_text(encoding="utf-8")
    dead_line = "  echo '%U/targets/%S/packages/packages.adb'; \\\n"
    if dead_line not in text:
        if "FeedSourcesAppendAPK" not in text:
            fail(f"FeedSourcesAppendAPK not found in {p}")
        print("  [OK] include/feeds.mk: dead per-target packages.adb line already absent")
        return

    p.write_text(text.replace(dead_line, "", 1), encoding="utf-8")
    print("  [PATCHED] include/feeds.mk: removed dead per-target packages.adb entry for out-of-tree rtl819x")


def patch_include_rootfs_mk(root: Path) -> None:
    p = root / "include/rootfs.mk"
    text = p.read_text(encoding="utf-8")
    if "-name '*.orig'" in text:
        print("  [OK] include/rootfs.mk: *.orig/*.rej rootfs cleanup already present")
        return

    old_line = "@-find $(1) -name .svn -o -name .git -o -name '.#*' | $(XARGS) rm -rf"
    new_line = "@-find $(1) \\( -name .svn -o -name .git -o -name '.#*' -o -name '*.orig' -o -name '*.rej' \\) | $(XARGS) rm -rf"
    if old_line not in text:
        fail(f"Could not find rootfs cleanup anchor in {p}")

    p.write_text(text.replace(old_line, new_line, 1), encoding="utf-8")
    print("  [PATCHED] include/rootfs.mk: strip leftover patch *.orig/*.rej files from rootfs")


def main() -> None:
    if len(sys.argv) != 2:
        fail(f"Usage: {sys.argv[0]} <openwrt_build_dir>")

    root = Path(sys.argv[1]).resolve()
    if not (root / "include/package.mk").is_file():
        fail(f"Not an OpenWrt source tree: {root}")

    print(f"Applying resilient upstream patches to {root}:")
    patch_include_package_mk(root)
    patch_netifd_utils_uc(root)
    patch_iwinfo_makefile(root)
    patch_tools_makefile(root)
    patch_include_feeds_mk(root)
    patch_include_rootfs_mk(root)
    print("ALL_UPSTREAM_PATCHES_OK")


if __name__ == "__main__":
    main()
