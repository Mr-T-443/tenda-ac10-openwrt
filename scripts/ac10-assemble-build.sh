#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Canonical, idempotent OpenWrt 6.18 Dumb AP + 5-Port Switch build script for Tenda AC10 (RTL8197F-VG)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/versions.sh" ]; then
  CANON_DIR="$SCRIPT_DIR"
else
  CANON_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
fi
TS7022_DIR="${TS7022_DIR:-$CANON_DIR/base-ts7022}"
BUILD_DIR="${BUILD_DIR:-$CANON_DIR/openwrt}"
SHARED_DL="${SHARED_DL:-}"
SHARED_CCACHE="${SHARED_CCACHE:-}"
REF_OPENWRT="${REF_OPENWRT:-}"
REF_TS7022="${REF_TS7022:-}"
JOBS="${JOBS:-$(( $(nproc 2>/dev/null || echo 4) + 1 ))}"
ASSEMBLE_ONLY=0

for arg in "$@"; do
  case "$arg" in
    --assemble-only) ASSEMBLE_ONLY=1 ;;
    -h|--help)
      echo "Usage: $0 [--assemble-only]"
      exit 0
      ;;
    *) echo "Unknown argument: $arg" >&2; exit 2 ;;
  esac
done

# shellcheck source=./versions.sh
source "$CANON_DIR/versions.sh"

say() { printf '\n=== [%s] %s ===\n' "$(date '+%H:%M:%S')" "$*"; }
die() { echo "FATAL: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Do not run OpenWrt builds as root."

for tool in git make python3 ccache dtc unsquashfs fakeroot; do
  command -v "$tool" >/dev/null 2>&1 || die "Required host tool missing: $tool"
done

# 1. Prepare clean pinned RTL819x base overlay (openwrt-ts7022)
if [ ! -d "$TS7022_DIR/.git" ]; then
  say "Cloning RTL819x base overlay -> $TS7022_DIR"
  if [ -d "$REF_TS7022/.git" ] && [ "$(git -C "$REF_TS7022" rev-parse --is-shallow-repository 2>/dev/null || echo true)" = "false" ]; then
    git clone --reference "$REF_TS7022" "$TS7022_BASE_URL" "$TS7022_DIR"
  else
    git clone "$TS7022_BASE_URL" "$TS7022_DIR"
  fi
fi
git -C "$TS7022_DIR" rev-parse --verify "${TS7022_BASE_COMMIT}^{commit}" >/dev/null 2>&1 || \
  git -C "$TS7022_DIR" fetch origin
git -C "$TS7022_DIR" checkout -q --detach "$TS7022_BASE_COMMIT"
git -C "$TS7022_DIR" reset --hard -q "$TS7022_BASE_COMMIT"
git -C "$TS7022_DIR" clean -fdq
[ "$(git -C "$TS7022_DIR" rev-parse HEAD)" = "$TS7022_BASE_COMMIT" ] || \
  die "TS7022 HEAD mismatch: got $(git -C "$TS7022_DIR" rev-parse HEAD), expected $TS7022_BASE_COMMIT"

# 2. Prepare clean pinned OpenWrt source tree
if [ ! -d "$BUILD_DIR/.git" ]; then
  say "Cloning OpenWrt ($OPENWRT_COMMIT) -> $BUILD_DIR"
  if [ -d "$REF_OPENWRT/.git" ] && [ "$(git -C "$REF_OPENWRT" rev-parse --is-shallow-repository 2>/dev/null || echo true)" = "false" ]; then
    git clone --reference "$REF_OPENWRT" "$OPENWRT_URL" "$BUILD_DIR"
  else
    git clone "$OPENWRT_URL" "$BUILD_DIR"
  fi
fi

cd "$BUILD_DIR"
git rev-parse --verify "${OPENWRT_COMMIT}^{commit}" >/dev/null 2>&1 || git fetch origin
git checkout -q --detach "$OPENWRT_COMMIT"
git reset --hard -q "$OPENWRT_COMMIT"
git clean -fdq -e build_dir -e staging_dir -e tmp -e bin -e dl -e .ccache -e feeds -e package/feeds
[ "$(git rev-parse HEAD)" = "$OPENWRT_COMMIT" ] || \
  die "OpenWrt HEAD mismatch: got $(git rev-parse HEAD), expected $OPENWRT_COMMIT"

# 3. Verify and apply upstream patch cleanly
say "Checking and applying patches/openwrt-upstream.patch"
git apply --check "$CANON_DIR/patches/openwrt-upstream.patch" || \
  die "openwrt-upstream.patch failed dry-run check against OpenWrt $OPENWRT_COMMIT"
git apply "$CANON_DIR/patches/openwrt-upstream.patch"

# 4. Copy base RTL819x overlay then canonical AC10 Dumb AP overlay, removing router/HWNAT files
say "Applying base RTL819x overlay + canonical Tenda AC10 Dumb AP overlay"
cp -a "$TS7022_DIR/openwrt/." .
cp -a "$CANON_DIR/overlay/." .
rm -f \
  target/linux/rtl819x/base-files/etc/uci-defaults/05_enable_flow_offloading \
  target/linux/rtl819x/base-files/etc/init.d/rtl819x-hwnat \
  target/linux/rtl819x/base-files/etc/init.d/rtl819x-hwnat-gate \
  target/linux/rtl819x/base-files/usr/share/nftables.d/table-post/20-rx23302-flowtable-eth0.nft \
  target/linux/rtl819x/base-files/usr/sbin/ts7022-roaming
chmod 755 \
  package/base-files/files/lib/upgrade/do_stage2 \
  package/base-files/files/lib/upgrade/stage2 \
  scripts/ac10-full-image.py \
  scripts/ac10-tftp-image.py \
  target/linux/rtl819x/base-files/usr/sbin/wifi-qos-tbf

# 5. Pre-build canonical integrity checks (Hardware + Dumb AP invariants)
say "Validating assembled AC10 Dumb AP source invariants"
grep -q 'SNOR_ID(0x68, 0x40, 0x17)' target/linux/rtl819x/patches-6.18/487-bohong-bh25q64-skip-sfdp.patch || die "Missing BH25Q64 ID"
grep -q 'SPI_NOR_SKIP_SFDP' target/linux/rtl819x/patches-6.18/487-bohong-bh25q64-skip-sfdp.patch || die "Missing SPI_NOR_SKIP_SFDP"
grep -q 'sck-gpios = <&gpio1 24 GPIO_ACTIVE_HIGH>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing SMI SCK"
grep -q 'sda-gpios = <&gpio1 23 GPIO_ACTIVE_HIGH>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing SMI SDA"
grep -q 'reset-gpios = <&gpio1 26 GPIO_ACTIVE_LOW>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing switch reset"
grep -q 'gpios = <&gpio1 3 GPIO_ACTIVE_LOW>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing blue:sys GPIO 35"
grep -q 'gpios = <&gpio1 1 GPIO_ACTIVE_LOW>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing blue:wifi GPIO 33"
grep -q 'gpios = <&gpio1 4 GPIO_ACTIVE_LOW>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing reset GPIO 36"
grep -q '"0:lan" "1:lan" "2:lan" "3:lan" "4:lan" "6t@eth0"' target/linux/rtl819x/base-files/etc/board.d/02_network || die "Missing 5-port LAN Dumb AP switch map"
grep -q 'ucidef_set_interface "lan" protocol "dhcp"' target/linux/rtl819x/base-files/etc/board.d/02_network || die "Missing lan dhcp in 02_network"
grep -qF 'TENDA\.lan_mac=' target/linux/rtl819x/base-files/etc/uci-defaults/06_switch_vlan_ids || die "Missing LAN factory MAC parser"
grep -q "reqprefix='no'" target/linux/rtl819x/base-files/etc/uci-defaults/06_switch_vlan_ids || die "Missing lan6 reqprefix=no"
grep -q "hostname='tenda-ac10'" target/linux/rtl819x/base-files/etc/uci-defaults/06_switch_vlan_ids || die "Missing tenda-ac10 hostname"
test ! -e target/linux/rtl819x/base-files/etc/uci-defaults/05_enable_flow_offloading || die "05_enable_flow_offloading still present"
test ! -e target/linux/rtl819x/base-files/etc/init.d/rtl819x-hwnat || die "rtl819x-hwnat still present"
test ! -e target/linux/rtl819x/base-files/etc/init.d/rtl819x-hwnat-gate || die "rtl819x-hwnat-gate still present"
grep -q 'tenda,ac10-vg) country=IN; base_ssid=Tenda-AC10 ;;' target/linux/rtl819x/base-files/lib/wifi/rtl8192cd.sh || die "Missing IN/Tenda-AC10 defaults"
grep -q 'IN).*echo 3' target/linux/rtl819x/base-files/lib/netifd/wireless/rtl8192cd.sh || die "Missing IN regdomain=3"
grep -q 'TENDA.wlan0_mac' target/linux/rtl819x/base-files/lib/netifd/wireless/rtl8192cd.sh || die "Missing Wi-Fi factory MAC parser"
grep -q '0xB8000844' target/linux/rtl819x/base-files/etc/init.d/rx23302-led || die "Missing E1 pinmux restore"
grep -q 'IMAGE_SIZE := 5952k' target/linux/rtl819x/image/rtl8197f.mk || die "Missing IMAGE_SIZE 5952k"
grep -q 'CVIMG_LOADER_START_ADDR := 0x80A00000' target/linux/rtl819x/image/rtl8197f.mk || die "Missing 0x80A00000 load addr"
grep -q 'RAMFS_COPY_BIN="/usr/bin/fwtool"' target/linux/rtl819x/base-files/lib/upgrade/platform.sh || die "Missing RAMFS_COPY_BIN"
grep -q 'RAMFS_COPY_DATA="/tmp/sysinfo/board_name"' target/linux/rtl819x/base-files/lib/upgrade/platform.sh || die "Missing RAMFS_COPY_DATA"
[ -x package/base-files/files/lib/upgrade/do_stage2 ] || die "do_stage2 is not executable"
[ -x target/linux/rtl819x/base-files/usr/sbin/wifi-qos-tbf ] || die "wifi-qos-tbf is not executable"
echo "ALL_SOURCE_INVARIANTS_OK"

# 6. Link shared download & ccache directories
if [ -n "$SHARED_DL" ]; then
  mkdir -p "$SHARED_DL"
  [ -L "$BUILD_DIR/dl" ] || rm -rf "$BUILD_DIR/dl"
  ln -sfn "$SHARED_DL" "$BUILD_DIR/dl"
fi
if [ -n "$SHARED_CCACHE" ]; then
  mkdir -p "$SHARED_CCACHE"
  [ -L "$BUILD_DIR/.ccache" ] || rm -rf "$BUILD_DIR/.ccache"
  ln -sfn "$SHARED_CCACHE" "$BUILD_DIR/.ccache"
fi

# 7. Pinned feeds & Dumb AP diffconfig
say "Configuring pinned feeds (packages + luci)"
cat > feeds.conf <<EOF_FEEDS
src-git packages $FEED_PACKAGES_URL^$FEED_PACKAGES_COMMIT
src-git luci $FEED_LUCI_URL^$FEED_LUCI_COMMIT
EOF_FEEDS

if [ -f feeds/packages.index ] && [ -f feeds/luci.index ] && \
   [ -d package/feeds/packages ] && [ -d package/feeds/luci ] && \
   [ "$(git -C feeds/packages rev-parse HEAD 2>/dev/null || true)" = "$FEED_PACKAGES_COMMIT" ] && \
   [ "$(git -C feeds/luci rev-parse HEAD 2>/dev/null || true)" = "$FEED_LUCI_COMMIT" ]; then
  say "Pinned feeds already checked out, indexed & installed"
else
  ./scripts/feeds update -a
  ./scripts/feeds install -a
fi

say "Applying Dumb AP ac10_vg.diffconfig + make defconfig"
cp target/linux/rtl819x/ac10_vg.diffconfig .config
make defconfig

# Verify Dumb AP defconfig invariants
grep -q '^CONFIG_TARGET_rtl819x_rtl8197f_DEVICE_tenda_ac10_vg=y$' .config || die "Target device not selected"
grep -q '^CONFIG_CCACHE=y$' .config || die "CONFIG_CCACHE not enabled"
grep -q '^CONFIG_TARGET_SQUASHFS_BLOCK_SIZE=1024$' .config || die "SquashFS block size not 1024"
for req in odhcp6c umdns tc-tiny kmod-sched-core kmod-ifb dropbear swconfig kmod-rtl8192cd wifi-scripts rtlmib; do
  grep -q "^CONFIG_PACKAGE_${req}=y$" .config || die "Required Dumb AP package missing: $req"
done
! grep -qE '^CONFIG_PACKAGE_(firewall4|nftables-json|nftables-nojson|kmod-nft-|kmod-nf-|libnftnl|libmnl|jansson|dnsmasq|odhcpd|luci|uhttpd|rpcd|ppp|kmod-ppp|liblucihttp|ucode-mod-html|libiwinfo|apk-mbedtls|ca-bundle|libmbedtls|zram-swap|kmod-zram).*=y$' .config || \
  die "Forbidden router/Tier1/Tier2 package unexpectedly enabled"
grep -q '^# CONFIG_KERNEL_SWAP is not set$' .config || die "CONFIG_KERNEL_SWAP unexpectedly enabled"
echo "DEFCONFIG_INVARIANTS_OK"

if [ "$ASSEMBLE_ONLY" -eq 1 ]; then
  say "Assembly & validation complete (--assemble-only)."
  exit 0
fi

# 8. Download & compile
say "Downloading sources (make -j$JOBS download)"
make -j"$JOBS" download

say "Building OpenWrt 6.18 Dumb AP for tenda_ac10_vg (make -j$JOBS)"
make -j"$JOBS"

say "Build completed! Running comprehensive pre-flash verification..."
"$CANON_DIR/ac10-verify-artifacts.sh" "$BUILD_DIR"
