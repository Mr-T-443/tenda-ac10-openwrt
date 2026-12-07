#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Standalone reproducible OpenWrt 6.18 build script for Tenda AC10 (RTL8197F-VG)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${WORK_DIR:-$REPO_ROOT}"
TS7022_DIR="${TS7022_DIR:-$WORK_DIR/openwrt-ts7022}"
BUILD_DIR="${BUILD_DIR:-$WORK_DIR/build-ac10}"
SHARED_DL="${SHARED_DL:-}"
SHARED_CCACHE="${SHARED_CCACHE:-}"
JOBS="${JOBS:-$(( $(nproc 2>/dev/null || echo 4) + 1 ))}"

# shellcheck source=../versions.sh
source "$REPO_ROOT/versions.sh"

say() { printf '\n=== [%s] %s ===\n' "$(date '+%H:%M:%S')" "$*"; }

if [ "$(id -u)" -eq 0 ]; then
  echo "ERROR: Do not run OpenWrt builds as root." >&2
  exit 1
fi

if [ ! -d "$TS7022_DIR/.git" ]; then
  say "Cloning RTL819x base overlay ($TS7022_BASE_COMMIT)"
  git clone "$TS7022_BASE_URL" "$TS7022_DIR"
fi
git -C "$TS7022_DIR" fetch -q origin || true
git -C "$TS7022_DIR" checkout -q "$TS7022_BASE_COMMIT"

if [ ! -d "$BUILD_DIR/.git" ]; then
  say "Cloning OpenWrt ($OPENWRT_COMMIT) -> $BUILD_DIR"
  git clone "$OPENWRT_URL" "$BUILD_DIR"
fi

cd "$BUILD_DIR"
git fetch -q origin || true
git checkout -q "$OPENWRT_COMMIT"
git reset --hard -q HEAD
git clean -fdq

say "Applying RTL819x base overlay + Tenda AC10 overlay + upstream patch"
cp -a "$TS7022_DIR/openwrt/." .
cp -a "$REPO_ROOT/overlay/." .
chmod 755 package/base-files/files/lib/upgrade/do_stage2 \
          package/base-files/files/lib/upgrade/stage2 \
          scripts/ac10-full-image.py \
          scripts/ac10-tftp-image.py
git apply "$REPO_ROOT/patches/openwrt-upstream.patch"

if [ -n "$SHARED_DL" ]; then
  mkdir -p "$SHARED_DL"
  rm -rf "$BUILD_DIR/dl"
  ln -sfn "$SHARED_DL" "$BUILD_DIR/dl"
fi
if [ -n "$SHARED_CCACHE" ]; then
  mkdir -p "$SHARED_CCACHE"
  rm -rf "$BUILD_DIR/.ccache"
  ln -sfn "$SHARED_CCACHE" "$BUILD_DIR/.ccache"
fi

say "Updating pinned feeds (packages + luci)"
cat > feeds.conf <<EOF_FEEDS
src-git packages $FEED_PACKAGES_URL^$FEED_PACKAGES_COMMIT
src-git luci $FEED_LUCI_URL^$FEED_LUCI_COMMIT
EOF_FEEDS
./scripts/feeds update -a
./scripts/feeds install -a

say "Configuring tenda_ac10_vg (8MB BH25Q64, 115200 UART, RTL8367RB-VB, RTL8812FE)"
cp target/linux/rtl819x/ac10_vg.diffconfig .config
make defconfig

say "Downloading source tarballs (make -j$JOBS download)"
make -j"$JOBS" download

say "Compiling OpenWrt Linux 6.18 (make -j$JOBS)"
make -j"$JOBS"

say "Build complete. Verifying key outputs:"
OUT_DIR="$BUILD_DIR/bin/targets/rtl819x/rtl8197f"
ls -lh "$OUT_DIR"/openwrt-rtl819x-rtl8197f-tenda_ac10_vg-*
sha256sum "$OUT_DIR"/openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-*.bin
