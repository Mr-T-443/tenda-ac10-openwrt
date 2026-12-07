# AGENTS.md — AI / LLM & Engineer Handoff Reference (Tenda AC10)

Read this file first when resuming work on the **Tenda AC10 (RTL8197F-VG)** OpenWrt 6.18 port from any new session or host.

---

## 1. Mission & Current Ground Truth

- **Hardware:** Tenda AC10 (`RTL8197F-VG` MIPS 24Kc, **8 MB Bohong/Boya `BH25Q64` SPI-NOR**, **128 MB DDR2**, external `RTL8367RB-VB` 5-port Gigabit switch, `RTL8197F` 2.4 GHz + PCIe `RTL8812FE` 5 GHz Wi-Fi).
- **Target Profile:** Ultra-lean headless **Dumb AP + 5-Port Gigabit Switch + Per-SSID `tc` TBF QoS** (`52` packages, `ac10_vg.diffconfig`), hostname **`ap_tenda`** / mDNS **`ap_tenda.local`** (no LuCI, no firewall4/nftables, no dnsmasq/odhcpd, no HWNAT, no PPPoE, no runtime `apk`, no ZRAM).
- **Pinned Base (`versions.sh`):**
  - OpenWrt: `82e2e4f492d58b5b6afaf5b55d8286c58da9c224` (`r35727-82e2e4f492`, Linux `6.18.41`)
  - Base RTL819x overlay: `rastral-null/openwrt-ts7022` @ `04eda80`
  - Feeds: `packages@712ee13a8374...`, `luci@4c0a4eda5ea1...`
- **Flash Layout (8 MB `BH25Q64`):**
  - `mtd0` (`0x000000–0x030000`, `192 KiB`, **READ-ONLY**): Realtek `v554` bootloader + factory config/MACs at `0x20000` (`TENDA.lan_mac`, `TENDA.wlan0_mac`, `TENDA.wlan1_mac`).
  - `mtd1` (`0x030000–0x270000`, `2.25 MiB` / `0x240000`): `cs6c` kernel + DTB.
  - `mtd2` (`0x270000–0x600000`, `3.56 MiB` / `0x390000`): Checksummed SquashFS rootfs (`1024` KiB block size).
  - `mtd3` (`0x600000–0x800000`, `2.00 MiB` / `0x200000`): Writable JFFS2 `/overlay`.

---

## 2. Hard Invariants (NEVER Violate)

1. **NEVER erase or overwrite `mtd0` (`0x000000–0x030000`).** It holds both the Realtek `v554` bootloader and factory MACs at `0x20000`.
2. **Keep `487-bohong-bh25q64-skip-sfdp.patch`:** Without `SPI_NOR_SKIP_SFDP` for JEDEC `0x684017`, `spi-sheipa` hangs the kernel during SFDP command `0x5A`.
3. **Keep `cs6c` load/burn/RAM ceiling intact:** `LOAD_ADDR=0x80A00000`, `BURN_ADDR=0x00030000`, `FULL_MAX=0x5D0000` (`6,094,848` B), `ram_end = 0x80A00000 + payload_len < 0x81000000` (avoiding LZMA decompressor overlap), and big-endian 16-bit checksum `sum16 == 0`.
4. **Keep `/lib/upgrade/do_stage2` executable (`0755`)** and keep `RAMFS_COPY_BIN="/usr/bin/fwtool"` + `RAMFS_COPY_DATA="/tmp/sysinfo/board_name"` in `lib/upgrade/platform.sh`. If `do_stage2` loses `+x` (mode `0644`), `sysupgrade` silently reboots without flashing!
5. **NEVER change `switch0` VLAN ID away from `9` (LAN) / `8` (WAN):** The internal RTL8197F switch drops all frames except VLAN `9` (`fid 0`) and `8` (`fid 1`, `PVCR0=00090008`). In Dumb AP mode, all 5 ports + CPU (`0 1 2 3 4 6t`) stay on **VLAN `9`** (`eth0.9` -> `br-lan`).
6. **Keep `devmem` enabled and `/etc/init.d/rx23302-led` at `START=95`:** `kmod-rtl8192cd` clobbers GPIO E1 pinmux on probe; `rx23302-led` re-asserts `0xB8000844 |= 0x10000000` before LED init (`START=96`) so `blue:wifi` works.
7. **Keep `patches/openwrt-upstream.patch` (`netifd/utils.uc` fix):** Without it, `ucode 2026-07-09` hits an infinite 100% CPU loop at EOF in `handler_load()`.
8. **No `rtl819x-hwnat` / `firewall4` in Dumb AP builds:** HWNAT bypasses Linux `tc` qdiscs and breaks `/usr/sbin/wifi-qos-tbf`.
9. **Driver is WEXT (`kmod-rtl8192cd`), NOT `mac80211`:** `iw` does not manage `wlan0`/`wlan1`; inspect live wireless telemetry via `uci show wireless` and `/proc/wlan{0,1}/{sta_info,mib_rf}`.
10. **SSH file copy:** `openssh-sftp-server` is omitted to save flash — always pass `scp -O` (legacy SCP protocol).
11. **UART baud rate is `115200 8N1`** (not `38400`).

---

## 3. Repository File Map

| Path | Role |
|---|---|
| `versions.sh` | Pinned OpenWrt, `packages`, `luci`, and `openwrt-ts7022` commits. |
| `scripts/ac10-assemble-build.sh` | Canonical idempotent assembly + build script (checks all source & defconfig invariants). |
| `scripts/ac10-verify-artifacts.sh` | Pre-flash verifier: `cs6c` headers, `sum16`, `ram_end`, `fwtool` JSON, 18 DTB checks, SquashFS `0755` `do_stage2`, Dumb AP & trim checks. |
| `scripts/build-ac10.sh` | Standalone clean-room build script. |
| `scripts/verify-router.sh` | Live SSH verification script (defaults to `root@ap_tenda.local`). |
| `overlay/` | Exact files applied on top of `openwrt-ts7022@04eda80` (DTS, `BH25Q64` patch, `ac10_vg.diffconfig`, image builders, `base-files`, `do_stage2`/`stage2`, `wifi-qos-tbf`). |
| `patches/openwrt-upstream.patch` | Upstream OpenWrt patches (`cvimg`, `iwinfo` WEXT, `netifd/utils.uc`, `feeds.mk`, `package.mk`). |
| `patches/ac10-vs-ts7022.patch` | Unified diff of AC10 changes vs `openwrt-ts7022@04eda80`. |
| `reference/` | Frozen `manifest`, `profiles.json`, `feeds.buildinfo`, `version.buildinfo`, `sha256sums.txt`. |
| `docs/01..09-*.md` | Complete topic manuals from hardware bring-up through live verification. |

---

## 4. Fast Commands for Common Tasks

```bash
# Full reproducible build + pre-flash verification
./scripts/ac10-assemble-build.sh
./scripts/ac10-verify-artifacts.sh ./openwrt

# Fast incremental rebuild after editing base-files in ./openwrt
cd openwrt && make -j5 package/base-files/{compile,install} target/linux/install json_overview_image_info checksum

# Live SSH upgrade (always use -O for scp)
scp -O openwrt/bin/targets/rtl819x/rtl8197f/openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin root@ap_tenda.local:/tmp/sysupgrade.bin
ssh root@ap_tenda.local 'sysupgrade -v /tmp/sysupgrade.bin'

# Live post-boot verification
./scripts/verify-router.sh root@ap_tenda.local

# Realtek <RealTek> TFTP recovery (host IP 192.168.1.2/24, router IP 192.168.1.6)
busybox tftp -p -l openwrt/bin/targets/rtl819x/rtl8197f/openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin -r ac10_618.bin 192.168.1.6
```
