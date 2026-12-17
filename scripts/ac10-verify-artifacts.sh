#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Comprehensive pre-flash verification for Tenda AC10 (RTL8197F-VG) Production Router artifacts
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${1:-$(cd "$SCRIPT_DIR/.." && pwd)/openwrt}"
OUT_DIR="$BUILD_DIR/bin/targets/rtl819x/rtl8197f"
DTB="$BUILD_DIR/build_dir/target-mipsel_24kc_musl/linux-rtl819x_rtl8197f/image-rtl8197f_tenda_ac10_vg.dtb"
FWTOOL="$BUILD_DIR/staging_dir/host/bin/fwtool"
PREFIX="openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs"

echo "=== 1. Artifact Presence, Sizes & Partition Bounds ==="
python3 - "$OUT_DIR" "$PREFIX" <<'PY'
import hashlib, os, struct, sys

out_dir, prefix = sys.argv[1], sys.argv[2]
KERNEL_PART = 0x240000  # 2,359,296 bytes (0x030000..0x270000)
ROOTFS_PART = 0x390000  # 3,735,552 bytes (0x270000..0x600000)
FULL_MAX    = 0x5D0000  # 6,094,848 bytes (5952 KiB)
LOAD_ADDR   = 0x80A00000
BURN_ADDR   = 0x00030000
LZMA_TEXT   = 0x81000000

def sum16(data: bytes) -> int:
    assert len(data) % 2 == 0, f"odd payload length {len(data)}"
    return sum(struct.unpack(f">{len(data)//2}H", data)) & 0xFFFF

required = ["tftp-factory.bin", "sysupgrade.bin", "full.bin", "kernel.bin", "rootfs.bin"]
for suf in required:
    p = os.path.join(out_dir, f"{prefix}-{suf}")
    assert os.path.isfile(p), f"MISSING artifact: {p}"
    d = open(p, "rb").read()
    sha = hashlib.sha256(d).hexdigest()
    print(f"  {suf:18s} {len(d):>9d} bytes  SHA256={sha}")

kd = open(os.path.join(out_dir, f"{prefix}-kernel.bin"), "rb").read()
sig, load, burn, klen = struct.unpack(">4sIII", kd[:16])
assert sig == b"cs6c" and load == LOAD_ADDR and burn == BURN_ADDR
assert len(kd) <= KERNEL_PART, f"kernel overflow: {len(kd)} > {KERNEL_PART}"
assert sum16(kd[16:16+klen]) == 0, "kernel sum16 != 0"
print(f"  [PASS] kernel.bin: cs6c load={load:#x} burn={burn:#x} sum16=0x0000 free={KERNEL_PART-len(kd)} B ({(KERNEL_PART-len(kd))//1024} KiB)")

rd = open(os.path.join(out_dir, f"{prefix}-rootfs.bin"), "rb").read()
assert rd[:4] in (b"hsqs", b"sqsh"), f"bad rootfs magic: {rd[:4]!r}"
assert len(rd) <= ROOTFS_PART, f"rootfs overflow: {len(rd)} > {ROOTFS_PART}"
assert sum16(rd) == 0, "rootfs sum16 != 0"
rfree_kib = (ROOTFS_PART - len(rd)) // 1024
print(f"  [PASS] rootfs.bin: magic={rd[:4].decode()} sum16=0x0000 free={ROOTFS_PART-len(rd)} B ({rfree_kib} KiB)")
if rfree_kib < 64:
    print(f"  [WARN] mtd2 rootfs headroom is low ({rfree_kib} KiB < 64 KiB); review package bloat before next monthly snapshot.")

fd = open(os.path.join(out_dir, f"{prefix}-full.bin"), "rb").read()
assert len(fd) <= FULL_MAX, f"full.bin overflow: {len(fd)} > {FULL_MAX}"
assert fd[:len(kd)] == kd
assert fd[KERNEL_PART:KERNEL_PART+4] in (b"hsqs", b"sqsh")
assert fd[KERNEL_PART:] == rd
print(f"  [PASS] full.bin: size={len(fd)} <= {FULL_MAX} (free={FULL_MAX-len(fd)} B), rootfs@0x240000 exact match")

td = open(os.path.join(out_dir, f"{prefix}-tftp-factory.bin"), "rb").read()
tsig, tload, tburn, tlen = struct.unpack(">4sIII", td[:16])
assert tsig == b"cs6c" and tload == LOAD_ADDR and tburn == BURN_ADDR
assert 16 + tlen == len(td), f"tftp len mismatch: 16+{tlen} != {len(td)}"
assert len(td) <= FULL_MAX, f"tftp overflow: {len(td)} > {FULL_MAX}"
assert td[KERNEL_PART:KERNEL_PART+4] in (b"hsqs", b"sqsh"), "tftp rootfs magic missing at 0x240000"
assert sum16(td[16:16+tlen]) == 0, "tftp sum16 != 0"
ram_end = tload + tlen
assert ram_end < LZMA_TEXT, f"RAM overlap: {ram_end:#x} >= {LZMA_TEXT:#x}"
print(f"  [PASS] tftp-factory.bin: cs6c load={tload:#x} burn={tburn:#x} sum16=0x0000 sq@0x240000 ram_end={ram_end:#x} (< {LZMA_TEXT:#x})")
PY

echo "=== 2. Verify sysupgrade.bin Metadata via fwtool ==="
SYSUP="$OUT_DIR/${PREFIX}-sysupgrade.bin"
META_JSON="$("$FWTOOL" -i - "$SYSUP")"
echo "  fwtool metadata: $META_JSON"
echo "$META_JSON" | grep -q '"tenda,ac10-vg"' || { echo "FAIL: tenda,ac10-vg missing in fwtool metadata"; exit 1; }
echo "  [PASS] fwtool metadata valid and contains tenda,ac10-vg"

echo "=== 3. Decompile & Audit Compiled DTB ==="
test -f "$DTB" || { echo "FAIL: DTB not found at $DTB"; exit 1; }
DTS_TMP="$(mktemp)"
SQ_TMP_DIR=""
trap 'rm -rf "$DTS_TMP" "$SQ_TMP_DIR"' EXIT
DTC_BIN="$(find "$BUILD_DIR/build_dir/target-mipsel_24kc_musl/linux-rtl819x_rtl8197f" -maxdepth 4 -path '*/scripts/dtc/dtc' -type f -executable 2>/dev/null | head -n1 || true)"
DTC_BIN="${DTC_BIN:-dtc}"
"$DTC_BIN" -I dtb -O dts -o "$DTS_TMP" "$DTB" 2>/dev/null
python3 - "$DTS_TMP" <<'PY'
import re, sys
dts = open(sys.argv[1]).read()
checks = [
    ("compatible tenda,ac10-vg", r'compatible\s*=\s*"tenda,ac10-vg(?:"|\\0)'),
    ("model Tenda AC10", r'model\s*=\s*"Tenda AC10 \(RTL8197F-VG\)"'),
    ("128MB RAM reg 0x8000000", r'reg\s*=\s*<0x00?\s+0x8000000>'),
    ("UART 115200 bootargs", r'console=ttyS0,115200'),
    ("MTD boot 0x0 0x30000", r'label\s*=\s*"boot"[\s\S]{0,120}reg\s*=\s*<0x00?\s+0x30000>'),
    ("MTD kernel 0x30000 0x240000", r'label\s*=\s*"kernel"[\s\S]{0,120}reg\s*=\s*<0x30000\s+0x240000>'),
    ("MTD rootfs 0x270000 0x390000", r'label\s*=\s*"rootfs"[\s\S]{0,120}reg\s*=\s*<0x270000\s+0x390000>'),
    ("MTD rootfs_data 0x600000 0x200000", r'label\s*=\s*"rootfs_data"[\s\S]{0,120}reg\s*=\s*<0x600000\s+0x200000>'),
    ("LED blue:sys GPIO 3 active-low", r'label\s*=\s*"blue:sys"[\s\S]{0,120}gpios\s*=\s*<0x[0-9a-f]+\s+0x0?3\s+0x0?1>'),
    ("LED blue:wifi GPIO 1 active-low", r'label\s*=\s*"blue:wifi"[\s\S]{0,120}gpios\s*=\s*<0x[0-9a-f]+\s+0x0?1\s+0x0?1>'),
    ("Keys gpio-keys-polled", r'compatible\s*=\s*"gpio-keys-polled"'),
    ("Reset GPIO 4 active-low", r'label\s*=\s*"reset"[\s\S]{0,160}gpios\s*=\s*<0x[0-9a-f]+\s+0x0?4\s+0x0?1>'),
    ("Switch rtl8367b", r'compatible\s*=\s*"realtek,rtl8367b"'),
    ("Switch SCK GPIO 24 (0x18)", r'sck-gpios\s*=\s*<0x[0-9a-f]+\s+0x18\s+0x0?0>'),
    ("Switch SDA GPIO 23 (0x17)", r'sda-gpios\s*=\s*<0x[0-9a-f]+\s+0x17\s+0x0?0>'),
    ("Switch RST GPIO 26 (0x1a)", r'reset-gpios\s*=\s*<0x[0-9a-f]+\s+0x1a\s+0x0?1>'),
    ("Switch cpu-port 6", r'realtek,cpu-port\s*=\s*<0x0?6>'),
    ("Switch extif RGMII 1000M", r'realtek,extif\s*=\s*<0x0?6\s+0x0?0\s+0x0?5\s+0x0?1\s+0x0?1\s+0x0?1\s+0x0?1\s+0x0?1\s+0x0?1\s+0x0?2>'),
]
for desc, pat in checks:
    if not re.search(pat, dts):
        print(f"DTB CHECK FAILED: {desc}", file=sys.stderr)
        print("--- DECOMPILED DTS ---", file=sys.stderr)
        print(dts, file=sys.stderr)
        sys.exit(1)
    print(f"  [PASS] DTB: {desc}")
PY

echo "=== 4. Inspect Built SquashFS Contents, Production Router Stack & Permissions ==="
SQ_TMP_DIR="$(mktemp -d)"
fakeroot unsquashfs -q -d "$SQ_TMP_DIR/root" "$OUT_DIR/${PREFIX}-rootfs.bin"
R="$SQ_TMP_DIR/root"

for f in \
  etc/ac10-release \
  etc/board.d/02_network \
  etc/uci-defaults/05_enable_flow_offloading \
  etc/uci-defaults/06_switch_vlan_ids \
  etc/uci-defaults/08-wireless-config \
  etc/uci-defaults/99-rx23302-leds \
  etc/init.d/rx23302-led \
  etc/init.d/rtl819x-hwnat \
  etc/init.d/rtl819x-hwnat-gate \
  etc/rc.button/reset \
  etc/umdns/openwrt-services.json \
  lib/wifi/rtl8192cd.sh \
  lib/netifd/wireless/rtl8192cd.sh \
  lib/upgrade/platform.sh \
  lib/upgrade/stage2 \
  lib/upgrade/do_stage2 \
  sbin/fw4 \
  usr/sbin/nft \
  usr/sbin/dnsmasq \
  usr/sbin/odhcpd \
  usr/sbin/odhcp6c \
  usr/sbin/pppd \
  usr/sbin/umdns \
  usr/sbin/uhttpd \
  sbin/rpcd \
  bin/uclient-fetch \
  usr/libexec/tc-tiny \
  usr/sbin/wifi-qos-tbf \
  usr/sbin/ac10-sysupgrade \
  www/luci-static/resources/view/system/flash.js \
  www/luci-static/resources/view/network/wireless.js; do
  test -f "$R/$f" || { echo "FAIL: Missing in SquashFS: $f"; exit 1; }
done

test -L "$R/sbin/tc" && [ "$(readlink "$R/sbin/tc")" = "/usr/libexec/tc-tiny" ] || { echo "FAIL: /sbin/tc symlink missing or wrong target"; exit 1; }

for exe in \
  lib/upgrade/do_stage2 \
  lib/upgrade/stage2 \
  usr/libexec/tc-tiny \
  usr/sbin/wifi-qos-tbf \
  usr/sbin/ac10-sysupgrade \
  usr/sbin/umdns \
  usr/sbin/pppd \
  usr/sbin/dnsmasq \
  usr/sbin/odhcpd \
  usr/sbin/uhttpd \
  sbin/fw4; do
  test -x "$R/$exe" || { echo "FAIL: /$exe is NOT executable"; exit 1; }
done

# Verify kernel modules for Wi-Fi, PPPoE, and tc QoS (TBF + police + IFB)
for ko in rtl8192cd.ko ppp_generic.ko pppoe.ko ifb.ko sch_tbf.ko sch_ingress.ko act_police.ko act_mirred.ko cls_u32.ko; do
  find "$R/lib/modules" -name "$ko" | grep -q . || { echo "FAIL: Missing kernel module in SquashFS: $ko"; exit 1; }
done

# Verify LuCI wireless patch for rtl8192cd was applied cleanly (works with minified JS)
grep -q "rtl8192cd" "$R/www/luci-static/resources/view/network/wireless.js" || {
  echo "FAIL: LuCI wireless.js missing rtl8192cd patch!"
  exit 1
}

# Verify AC10 Production Router config invariants inside SquashFS
grep -q 'RAMFS_COPY_BIN="/usr/bin/fwtool"' "$R/lib/upgrade/platform.sh" || { echo "FAIL: RAMFS_COPY_BIN missing"; exit 1; }
grep -q 'RAMFS_COPY_DATA="/tmp/sysinfo/board_name"' "$R/lib/upgrade/platform.sh" || { echo "FAIL: RAMFS_COPY_DATA missing"; exit 1; }
grep -q 'platform_copy_config()' "$R/lib/upgrade/platform.sh" || { echo "FAIL: platform_copy_config missing"; exit 1; }
grep -q '"0:lan" "1:lan" "2:lan" "3:lan" "4:wan" "6t@eth0"' "$R/etc/board.d/02_network" || { echo "FAIL: 4-LAN + 1-WAN map missing"; exit 1; }
grep -qF 'TENDA\.lan_mac=' "$R/etc/uci-defaults/06_switch_vlan_ids" || { echo "FAIL: TENDA.lan_mac missing"; exit 1; }
grep -q "ip6assign='60'" "$R/etc/uci-defaults/06_switch_vlan_ids" || { echo "FAIL: ip6assign=60 missing"; exit 1; }
grep -q "reqprefix='auto'" "$R/etc/uci-defaults/06_switch_vlan_ids" || { echo "FAIL: wan6 reqprefix=auto missing"; exit 1; }
grep -q "mtu_fix='1'" "$R/etc/uci-defaults/05_enable_flow_offloading" || { echo "FAIL: WAN PPPoE mtu_fix=1 missing"; exit 1; }
grep -q 'country=IN; base_ssid=Tenda-AC10' "$R/lib/wifi/rtl8192cd.sh" || { echo "FAIL: country=IN missing"; exit 1; }
grep -q 'TENDA.wlan0_mac' "$R/lib/netifd/wireless/rtl8192cd.sh" || { echo "FAIL: Wi-Fi MAC parser missing"; exit 1; }
grep -q '0xB8000844' "$R/etc/init.d/rx23302-led" || { echo "FAIL: E1 pinmux fix missing"; exit 1; }
ls "$R"/usr/lib/libiwinfo.so* >/dev/null 2>&1 || { echo "FAIL: libiwinfo missing"; exit 1; }

# Syntax-check all custom shell scripts inside SquashFS
for shf in \
  etc/board.d/02_network \
  etc/uci-defaults/05_enable_flow_offloading \
  etc/uci-defaults/06_switch_vlan_ids \
  etc/uci-defaults/08-wireless-config \
  etc/uci-defaults/99-rx23302-leds \
  etc/init.d/rx23302-led \
  etc/init.d/rtl819x-hwnat \
  etc/init.d/rtl819x-hwnat-gate \
  etc/rc.button/reset \
  lib/wifi/rtl8192cd.sh \
  lib/netifd/wireless/rtl8192cd.sh \
  lib/upgrade/platform.sh \
  lib/upgrade/stage2 \
  lib/upgrade/do_stage2 \
  usr/sbin/wifi-qos-tbf \
  usr/sbin/ac10-sysupgrade; do
  sh -n "$R/$shf" || { echo "FAIL: Shell syntax error in SquashFS /$shf"; exit 1; }
done
python3 -m json.tool "$R/etc/umdns/openwrt-services.json" >/dev/null || { echo "FAIL: Invalid JSON in /etc/umdns/openwrt-services.json"; exit 1; }

# Verify justified removals are absent
for absent in usr/bin/apk usr/bin/usign usr/sbin/ustp etc/init.d/zram; do
  if [ -e "$R/$absent" ]; then
    echo "FAIL: Excluded artifact still present: $absent"
    exit 1
  fi
done
! find "$R/lib/modules" -name 'zram.ko' | grep -q . || { echo "FAIL: zram.ko unexpectedly present"; exit 1; }
! find "$R" \( -name '*.orig' -o -name '*.rej' \) | grep -q . || { echo "FAIL: Leftover patch .orig/.rej files found in SquashFS"; exit 1; }

echo "=== 5. Top 20 Largest Uncompressed Files in SquashFS (Flash Budget Audit) ==="
find "$R" -type f -printf '  %10s  %P\n' | sort -nr | awk 'NR<=20'

echo "  [PASS] SquashFS: IPv4/IPv6, PPPoE, mDNS (umdns), LuCI (with rtl8192cd patch), tc+police+IFB QoS, ac10-sysupgrade, shell syntax (16 scripts), and do_stage2 ($(stat -c '%a' "$R/lib/upgrade/do_stage2")) verified!"
echo "=== ALL PRE-FLASH VERIFICATIONS PASSED ==="
