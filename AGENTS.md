# AGENTS.md — AI / LLM & Engineer Handoff Reference (Tenda AC10)

Read this file first when resuming work on the **Tenda AC10 (RTL8197F-VG)** OpenWrt 6.18 port from any new session or host.

---

## 1. Mission & Current Ground Truth

- **Hardware:** Tenda AC10 (`RTL8197F-VG` MIPS 24Kc, **8 MB Bohong/Boya `BH25Q64` SPI-NOR**, **128 MB DDR2**, external `RTL8367RB-VB` 5-port Gigabit switch, `RTL8197F` 2.4 GHz + PCIe `RTL8812FE` 5 GHz Wi-Fi).
- **Target Profile:** Full **Production Dual-Stack Router** (`ac10_vg.diffconfig`), hostname **`Tenda-AC10`** (`Tenda-AC10.lan` / `Tenda-AC10.local`):
  - Native IPv4/IPv6 (`dnsmasq`, `odhcpd-ipv6only`, `odhcp6c`, `firewall4`/`nftables`, Software Flow Offloading)
  - Complete mDNS / `.local` discovery (`umdns` + `/etc/umdns/openwrt-services.json`)
  - Complete Dual-Band Wi-Fi (`kmod-rtl8192cd`, `rtlmib`, WEXT `libiwinfo`, patched LuCI wireless UI)
  - Complete PPPoE WAN (`ppp`, `ppp-mod-pppoe`, `luci-proto-ppp`, automatic WAN `mtu_fix=1` MSS clamping)
  - Lightweight `tc` QoS (`tc-tiny`, `kmod-sched-core`, `kmod-sched-act-police`, `kmod-ifb`, `/usr/sbin/wifi-qos-tbf`)
  - Full LuCI Web UI (`luci-light` — omits only `luci-app-package-manager`) + `/usr/sbin/ac10-sysupgrade` GitHub-Releases updater/rollback helper (`uclient-fetch`, `libustream-mbedtls`, `ca-bundle`)
  - Justified flash optimizations: `1024 KiB` SquashFS, `-Os`/MIPS16/sstrip, runtime `apk-mbedtls`/`luci-app-package-manager`/`zlib`, `zram-swap`/`CONFIG_KERNEL_SWAP`, and `ustp` excluded to keep comfortable `mtd2` (`3,648 KiB`) headroom.
- **Automated CI/CD:** `.github/workflows/build-firmware.yml` builds monthly on the **first Monday of every month** against upstream OpenWrt `main` (`6.18`) and supports manual `workflow_dispatch` (`latest` or `pinned` baseline in `versions.sh`). Heavy compilation runs on GitHub Actions, not locally.
- **Flash Layout (8 MB `BH25Q64`):**
  - `mtd0` (`0x000000–0x030000`, `192 KiB`, **READ-ONLY**): Realtek `v554` bootloader + factory config/MACs at `0x20000` (`TENDA.lan_mac`, `TENDA.wlan0_mac` = 5G, `TENDA.wlan1_mac` = 2.4G).
  - `mtd1` (`0x030000–0x270000`, `2.25 MiB` / `0x240000`): `cs6c` kernel + DTB.
  - `mtd2` (`0x270000–0x600000`, `3.56 MiB` / `0x390000`): Checksummed SquashFS rootfs (`1024` KiB block size).
  - `mtd3` (`0x600000–0x800000`, `2.00 MiB` / `0x200000`): Writable JFFS2 `/overlay`.

---

## 2. Hard Invariants (NEVER Violate)

1. **NEVER erase or overwrite `mtd0` (`0x000000–0x030000`).** It holds both the Realtek `v554` bootloader and factory MACs at `0x20000`.
2. **Keep `487-bohong-bh25q64-skip-sfdp.patch`:** Without `SPI_NOR_SKIP_SFDP` for JEDEC `0x684017`, `spi-sheipa` hangs the kernel during SFDP command `0x5A`.
3. **Keep `cs6c` load/burn/RAM ceiling intact:** `LOAD_ADDR=0x80A00000`, `BURN_ADDR=0x00030000`, `FULL_MAX=0x5D0000` (`6,094,848` B), `ram_end = 0x80A00000 + payload_len < 0x81000000`, and big-endian 16-bit checksum `sum16 == 0`.
4. **Keep `/lib/upgrade/do_stage2` executable (`0755`)** and keep `RAMFS_COPY_BIN="/usr/bin/fwtool"` + `RAMFS_COPY_DATA="/tmp/sysinfo/board_name"` in `lib/upgrade/platform.sh`. If `do_stage2` loses `+x`, `sysupgrade` silently reboots without flashing!
5. **NEVER change `switch0` VLAN IDs away from `9` (LAN) and `8` (WAN):** The internal RTL8197F switch drops all frames except VLAN `9` (`0 1 2 3 6t`, FID `0`) and VLAN `8` (`4 6t`, FID `1`).
6. **Keep `devmem` enabled and `/etc/init.d/rx23302-led` at `START=95`:** `kmod-rtl8192cd` clobbers GPIO E1 pinmux on probe; `rx23302-led` re-asserts `0xB8000844 |= 0x10000000` before LED init (`START=96`).
7. **Use `scripts/apply-upstream-patches.py`** instead of brittle monolithic patches so monthly upstream OpenWrt `main` builds adapt cleanly when upstream merges fixes (like `netifd/utils.uc`) while still failing loudly if any required hook breaks.
8. **Keep `flow_offloading_hw='0'` as default:** Hardware NAT (`rtl819x-hwnat`) is available as an opt-in LuCI toggle, while Software Flow Offloading (`flow_offloading='1'`) stays default so `tc` per-SSID/interface shaping (`wifi-qos-tbf`) works without HWNAT bypass.
9. **Driver is WEXT (`kmod-rtl8192cd`), NOT `mac80211`:** Ensure `iwinfo` builds with `BACKENDS="nl80211 wext"` and `luci-mod-network` applies `100-rx23302-wireless-rtl8192cd.patch`.
10. **SSH file copy:** `openssh-sftp-server` is omitted to save flash — always pass `scp -O`.
11. **UART baud rate is `115200 8N1`**.

---

## 3. Repository File Map

| Path | Role |
|---|---|
| `.github/workflows/build-firmware.yml` | Monthly (first Monday) + manual GitHub Actions build, pre-flash verification & Release publisher. |
| `versions.sh` | Pinned known-good baseline commits + upstream branch metadata (`main` / `master`). |
| `scripts/apply-upstream-patches.py` | Resilient, fail-loudly upstream patcher (`package.mk`, `utils.uc`, `iwinfo`, `tools/Makefile`, `feeds.mk`). |
| `scripts/ac10-assemble-build.sh` | Canonical idempotent assembly + build script (`OPENWRT_REF=pinned|latest`, `--assemble-only`). |
| `scripts/ac10-verify-artifacts.sh` | Strict pre-flash verifier (`cs6c`, `sum16`, `ram_end`, `fwtool`, 18 DTB checks, SquashFS binary/kmod/patch/permission checks). |
| `scripts/verify-router.sh` | Live SSH post-boot verification script for physical hardware. |
| `overlay/` | Exact Tenda AC10 files overlaid on `openwrt-ts7022` (DTS, `BH25Q64` patch, `ac10_vg.diffconfig`, image builders, `base-files`, `do_stage2`/`stage2`, `wifi-qos-tbf`, `ac10-sysupgrade`, `umdns` services). |
| `docs/01..09-*.md` | Complete hardware, build, upgrade, networking, troubleshooting & verification manuals. |

---

## 4. Fast Commands

```bash
# Trigger automated cloud build via GitHub Actions (preferred)
gh workflow run build-firmware.yml -R Mr-T-443/tenda-ac10-openwrt -f source_mode=latest -f publish_release=true

# On the router: check / upgrade / roll back releases seamlessly
ac10-sysupgrade check
ac10-sysupgrade list
ac10-sysupgrade upgrade

# Live post-boot verification on physical hardware
./scripts/verify-router.sh root@192.168.1.1

# Realtek <RealTek> TFTP recovery (host IP 192.168.1.2/24, router IP 192.168.1.6)
busybox tftp -p -l openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin -r ac10_618.bin 192.168.1.6
```
