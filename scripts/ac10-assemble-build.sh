#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Canonical, idempotent OpenWrt 6.18 production dual-stack router build script
# for Tenda AC10 (RTL8197F-VG, 8 MB BH25Q64, 128 MB DDR2, RTL8367RB-VB, RTL8812FE).
#
# Environment overrides:
#   OPENWRT_REF=pinned|latest|<commit>   (default: pinned from versions.sh)
#   FEEDS_REF=pinned|latest              (default: matches OPENWRT_REF)
#   OPENWRT_MIRROR_FEEDS=1               (use github.com/openwrt/{packages,luci} mirrors)
#   RELEASE_TAG=<tag>                    (stamped into /etc/ac10-release)
#   GITHUB_REPO=<owner/repo>             (default: Mr-T-443/tenda-ac10-openwrt)
#   TS7022_DIR, BUILD_DIR, SHARED_DL, SHARED_CCACHE, REF_OPENWRT, REF_TS7022, JOBS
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
OPENWRT_REF="${OPENWRT_REF:-pinned}"
FEEDS_REF="${FEEDS_REF:-$OPENWRT_REF}"
OPENWRT_MIRROR_FEEDS="${OPENWRT_MIRROR_FEEDS:-0}"
RELEASE_TAG="${RELEASE_TAG:-local-$(date -u +%Y%m%d)}"
GITHUB_REPO="${GITHUB_REPO:-Mr-T-443/tenda-ac10-openwrt}"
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

# shellcheck source=../versions.sh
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

# 2. Prepare OpenWrt source tree (pinned baseline or latest upstream main snapshot)
if [ ! -d "$BUILD_DIR/.git" ]; then
  say "Cloning OpenWrt ($OPENWRT_URL) -> $BUILD_DIR"
  if [ -d "$REF_OPENWRT/.git" ] && [ "$(git -C "$REF_OPENWRT" rev-parse --is-shallow-repository 2>/dev/null || echo true)" = "false" ]; then
    git clone --reference "$REF_OPENWRT" "$OPENWRT_URL" "$BUILD_DIR"
  else
    git clone "$OPENWRT_URL" "$BUILD_DIR"
  fi
fi

cd "$BUILD_DIR"
if [ "$OPENWRT_REF" = "latest" ]; then
  say "Fetching latest upstream OpenWrt ($OPENWRT_BRANCH)"
  git fetch origin "$OPENWRT_BRANCH"
  TARGET_OPENWRT_COMMIT="$(git rev-parse FETCH_HEAD)"
elif [ "$OPENWRT_REF" = "pinned" ]; then
  TARGET_OPENWRT_COMMIT="$OPENWRT_COMMIT"
  git rev-parse --verify "${TARGET_OPENWRT_COMMIT}^{commit}" >/dev/null 2>&1 || git fetch origin
else
  TARGET_OPENWRT_COMMIT="$OPENWRT_REF"
  git rev-parse --verify "${TARGET_OPENWRT_COMMIT}^{commit}" >/dev/null 2>&1 || git fetch origin
fi

git checkout -q --detach "$TARGET_OPENWRT_COMMIT"
git reset --hard -q "$TARGET_OPENWRT_COMMIT"
git clean -fdq -e build_dir -e staging_dir -e tmp -e bin -e dl -e .ccache -e feeds -e package/feeds
RESOLVED_OPENWRT_COMMIT="$(git rev-parse HEAD)"
say "OpenWrt HEAD: $RESOLVED_OPENWRT_COMMIT ($(git log -1 --format='%cs %s'))"

# Compatibility gate: rtl819x target requires Linux 6.18 generic kernel definition
[ -f target/linux/generic/kernel-6.18 ] || \
  die "Upstream OpenWrt $RESOLVED_OPENWRT_COMMIT no longer provides target/linux/generic/kernel-6.18 (rtl819x patches target 6.18)."
LINUX_PATCHLEVEL="$(sed -n 's/^LINUX_VERSION-6\.18[[:space:]]*=[[:space:]]*//p' target/linux/generic/kernel-6.18 | tr -d '[:space:]')"
KERNEL_VERSION="6.18${LINUX_PATCHLEVEL}"
say "Verified upstream Linux kernel compatibility: $KERNEL_VERSION"

# 3. Apply resilient upstream OpenWrt patches
say "Applying resilient upstream patches (scripts/apply-upstream-patches.py)"
python3 "$CANON_DIR/scripts/apply-upstream-patches.py" "$BUILD_DIR"

# Warn if upstream OpenWrt changed stage2/do_stage2 significantly (so JFFS2 fix stays audited)
if [ -f package/base-files/files/lib/upgrade/stage2 ]; then
  if ! grep -q 'switch_to_ramfs()' package/base-files/files/lib/upgrade/stage2; then
    echo "WARN: Upstream stage2 structure changed; review overlay/package/base-files/files/lib/upgrade/stage2" >&2
  fi
fi

# 4. Copy base RTL819x overlay then canonical Tenda AC10 production router overlay
say "Applying base RTL819x overlay + Tenda AC10 production router overlay"
cp -a "$TS7022_DIR/openwrt/." .
cp -a "$CANON_DIR/overlay/." .

# Remove TS-7022-specific roaming helper not used on Tenda AC10
rm -f target/linux/rtl819x/base-files/usr/sbin/ts7022-roaming

# Upstream OpenWrt commit 4a90fed4 removed ARCH_FORCE_MAX_ORDER from generic/config-6.18;
# ensure rtl819x sets the MIPS 32-bit default (10) explicitly.
if ! grep -q '^CONFIG_ARCH_FORCE_MAX_ORDER=' target/linux/rtl819x/config-6.18; then
  echo 'CONFIG_ARCH_FORCE_MAX_ORDER=10' >> target/linux/rtl819x/config-6.18
fi

# Stamp release metadata into SquashFS for ac10-sysupgrade & diagnostics
OPENWRT_REV="$("./scripts/getver.sh" 2>/dev/null || echo "$RESOLVED_OPENWRT_COMMIT")"
cat > target/linux/rtl819x/base-files/etc/ac10-release <<EOF_REL
AC10_RELEASE_TAG='${RELEASE_TAG}'
GITHUB_REPO='${GITHUB_REPO}'
OPENWRT_COMMIT='${RESOLVED_OPENWRT_COMMIT}'
OPENWRT_VERSION='${OPENWRT_REV}'
KERNEL_VERSION='${KERNEL_VERSION}'
TS7022_BASE_COMMIT='${TS7022_BASE_COMMIT}'
BUILD_DATE_UTC='$(date -u +%Y-%m-%dT%H:%M:%SZ)'
EOF_REL

chmod 755 \
  package/base-files/files/lib/upgrade/do_stage2 \
  package/base-files/files/lib/upgrade/stage2 \
  scripts/ac10-full-image.py \
  scripts/ac10-tftp-image.py \
  target/linux/rtl819x/base-files/etc/board.d/02_network \
  target/linux/rtl819x/base-files/etc/init.d/rx23302-led \
  target/linux/rtl819x/base-files/etc/init.d/rtl819x-hwnat \
  target/linux/rtl819x/base-files/etc/init.d/rtl819x-hwnat-gate \
  target/linux/rtl819x/base-files/etc/rc.button/reset \
  target/linux/rtl819x/base-files/etc/uci-defaults/05_enable_flow_offloading \
  target/linux/rtl819x/base-files/etc/uci-defaults/06_switch_vlan_ids \
  target/linux/rtl819x/base-files/etc/uci-defaults/08-wireless-config \
  target/linux/rtl819x/base-files/etc/uci-defaults/99-rx23302-leds \
  target/linux/rtl819x/base-files/usr/sbin/wifi-qos-tbf \
  target/linux/rtl819x/base-files/usr/sbin/ac10-sysupgrade

# 5. Pre-build canonical integrity checks (Hardware + Production Router invariants)
say "Validating assembled AC10 production router source invariants"
grep -q 'SNOR_ID(0x68, 0x40, 0x17)' target/linux/rtl819x/patches-6.18/487-bohong-bh25q64-skip-sfdp.patch || die "Missing BH25Q64 ID"
grep -q 'SPI_NOR_SKIP_SFDP' target/linux/rtl819x/patches-6.18/487-bohong-bh25q64-skip-sfdp.patch || die "Missing SPI_NOR_SKIP_SFDP"
grep -q 'sck-gpios = <&gpio1 24 GPIO_ACTIVE_HIGH>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing SMI SCK"
grep -q 'sda-gpios = <&gpio1 23 GPIO_ACTIVE_HIGH>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing SMI SDA"
grep -q 'reset-gpios = <&gpio1 26 GPIO_ACTIVE_LOW>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing switch reset"
grep -q 'gpios = <&gpio1 3 GPIO_ACTIVE_LOW>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing blue:sys GPIO 35"
grep -q 'gpios = <&gpio1 1 GPIO_ACTIVE_LOW>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing blue:wifi GPIO 33"
grep -q 'gpios = <&gpio1 4 GPIO_ACTIVE_LOW>' target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts || die "Missing reset GPIO 36"
grep -q '"0:lan" "1:lan" "2:lan" "3:lan" "4:wan" "6t@eth0"' target/linux/rtl819x/base-files/etc/board.d/02_network || die "Missing 4-LAN + 1-WAN router switch map"
grep -q 'ucidef_set_interface "lan" protocol "static"' target/linux/rtl819x/base-files/etc/board.d/02_network || die "Missing static lan in 02_network"
grep -qF 'TENDA\.lan_mac=' target/linux/rtl819x/base-files/etc/uci-defaults/06_switch_vlan_ids || die "Missing LAN factory MAC parser"
grep -q "ip6assign='60'" target/linux/rtl819x/base-files/etc/uci-defaults/06_switch_vlan_ids || die "Missing lan ip6assign=60"
grep -q "reqprefix='auto'" target/linux/rtl819x/base-files/etc/uci-defaults/06_switch_vlan_ids || die "Missing wan6 reqprefix=auto"
grep -q "mtu_fix='1'" target/linux/rtl819x/base-files/etc/uci-defaults/05_enable_flow_offloading || die "Missing WAN PPPoE mtu_fix=1"
grep -q '\[ "$sw" = "1" \] && \[ "$hw" = "0" \]' target/linux/rtl819x/base-files/etc/init.d/rtl819x-hwnat || die "Missing hardened rtl819x-hwnat sw&&!hw guard"
grep -q 'rate_mbit \* 2' target/linux/rtl819x/base-files/usr/sbin/wifi-qos-tbf || die "Missing HZ=100 burst formula in wifi-qos-tbf"
grep -q 'check_mtd_layout' target/linux/rtl819x/base-files/usr/sbin/ac10-sysupgrade || die "Missing MTD layout guard in ac10-sysupgrade"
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
[ -x target/linux/rtl819x/base-files/usr/sbin/ac10-sysupgrade ] || die "ac10-sysupgrade is not executable"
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

# 7. Configure feeds (pinned or latest) & apply diffconfig
if [ "$OPENWRT_MIRROR_FEEDS" = "1" ]; then
  PKG_URL="https://github.com/openwrt/packages.git"
  LUCI_URL="https://github.com/openwrt/luci.git"
else
  PKG_URL="$FEED_PACKAGES_URL"
  LUCI_URL="$FEED_LUCI_URL"
fi

if [ "$FEEDS_REF" = "latest" ]; then
  say "Configuring latest upstream feeds (packages + luci)"
  cat > feeds.conf <<EOF_FEEDS
src-git packages ${PKG_URL};${FEED_PACKAGES_BRANCH}
src-git luci ${LUCI_URL};${FEED_LUCI_BRANCH}
EOF_FEEDS
  ./scripts/feeds update -a
  ./scripts/feeds install -a
else
  say "Configuring pinned feeds (packages + luci)"
  cat > feeds.conf <<EOF_FEEDS
src-git packages ${PKG_URL}^${FEED_PACKAGES_COMMIT}
src-git luci ${LUCI_URL}^${FEED_LUCI_COMMIT}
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
fi

say "Applying production router ac10_vg.diffconfig + make defconfig"
cp target/linux/rtl819x/ac10_vg.diffconfig .config
make defconfig

# Verify production router defconfig invariants
grep -q '^CONFIG_TARGET_rtl819x_rtl8197f_DEVICE_tenda_ac10_vg=y$' .config || die "Target device not selected"
grep -q '^CONFIG_CCACHE=y$' .config || die "CONFIG_CCACHE not enabled"
grep -q '^CONFIG_TARGET_SQUASHFS_BLOCK_SIZE=1024$' .config || die "SquashFS block size not 1024"
for req in \
  dnsmasq firewall4 nftables-json kmod-nft-offload \
  odhcp6c odhcpd-ipv6only \
  ppp ppp-mod-pppoe kmod-ppp kmod-pppoe \
  umdns \
  luci-light luci-mod-admin-full luci-app-firewall luci-proto-ipv6 luci-proto-ppp uhttpd rpcd libiwinfo \
  uclient-fetch libustream-mbedtls ca-bundle \
  tc-tiny kmod-sched-core kmod-sched-act-police kmod-ifb \
  dropbear swconfig kmod-rtl8192cd wifi-scripts rtlmib; do
  grep -q "^CONFIG_PACKAGE_${req}=y$" .config || die "Required production router package missing: $req"
done
! grep -qE '^CONFIG_PACKAGE_(apk-mbedtls|apk-openssl|luci-app-package-manager|usign|openwrt-keyring|zram-swap|kmod-zram|ustp)=y$' .config || \
  die "Excluded optimization package unexpectedly enabled"
grep -q '^# CONFIG_KERNEL_SWAP is not set$' .config || die "CONFIG_KERNEL_SWAP unexpectedly enabled"
grep -q '^# CONFIG_DROPBEAR_LEGACY_COMPAT is not set$' .config || die "DROPBEAR_LEGACY_COMPAT unexpectedly enabled"
grep -q '^# CONFIG_MBEDTLS_DES_C is not set$' .config || die "MBEDTLS_DES_C unexpectedly enabled"
echo "DEFCONFIG_INVARIANTS_OK"

if [ "$ASSEMBLE_ONLY" -eq 1 ]; then
  say "Assembly & validation complete (--assemble-only)."
  exit 0
fi

# 8. Download, verify kernel patches, sync new upstream Kconfig symbols & compile
say "Downloading sources (make -j$JOBS download)"
make -j"$JOBS" download

say "Compiling host tools & verifying Linux $KERNEL_VERSION patches"
make -j"$JOBS" tools/compile
make target/linux/prepare V=s

say "Compiling & installing MIPS toolchain, then syncing kernel Kconfig defaults"
make -j"$JOBS" toolchain/install
{ yes '' || true; } | make kernel_oldconfig V=s

say "Building OpenWrt $KERNEL_VERSION production router firmware for tenda_ac10_vg (make -j$JOBS)"
make -j"$JOBS"

say "Build completed! Running comprehensive pre-flash verification..."
"$CANON_DIR/scripts/ac10-verify-artifacts.sh" "$BUILD_DIR"
