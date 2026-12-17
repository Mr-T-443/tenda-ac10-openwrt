# 09 — Verification Report (CI Pre-Flash Audits & Physical Hardware History)

This document separates **automated CI pre-flash verification** (executed on every GitHub Actions build prior to release) from **physical hardware testing** (which requires flashing a live Tenda AC10 unit).

---

## 1. Current Production Dual-Stack Router Pipeline (`2026-12-17`)

### First Verified Cloud Release: `v2026.12.17-c943fbc8` (Run `#50091767258`)
- **OpenWrt Upstream:** `SNAPSHOT r39497-c943fbc8b7` (`c943fbc8b7ceb5f01c05da382a099eb99f75f883`), Linux `6.18.68`, `109` packages.
- **Automated CI Verification (`scripts/ac10-verify-artifacts.sh`):** **PASS** (100%):
  - `kernel.bin` (`mtd1`, `2,304 KiB`): `1,994,530` B (`356 KiB` free, `cs6c`, `0x80A00000`/`0x00030000`, `sum16=0x0000`)
  - `rootfs.bin` (`mtd2`, `3,648 KiB`): `3,706,882` B (`27 KiB` free, `hsqs`, `sum16=0x0000`)
  - `tftp-factory.bin`: `6,066,178` B (`ram_end=0x80fc8ff2 < 0x81000000`, `sum16=0x0000`)
  - `sysupgrade.bin`: `6,066,445` B (`fwtool` metadata valid for `tenda,ac10-vg`)
  - All 18 compiled DTB hardware checks passed.
  - Full SquashFS audit passed (`dnsmasq`, `firewall4`, `nft`, `odhcp6c`, `odhcpd-ipv6only`, `pppd`, `umdns`, `luci-light` with patched `wireless.js` + `flash.js`, `uclient-fetch` + `ca-bundle`, `tc-tiny` + `sch_tbf`/`act_police`/`ifb`, `ac10-sysupgrade`, `wifi-qos-tbf`, `do_stage2` mode `0755`).
- **Subsequent Hardening Follow-Up:** Removed dead-weight `usign`/`openwrt-keyring`, disabled legacy SSH/TLS algorithms (`DROPBEAR_LEGACY_COMPAT`, `MBEDTLS_DES_C`/`CMAC`/`NIST_KW`/`PSK`/`SECP256K1`/`SECP521R1`), fixed `CONFIG_HZ=100` TBF burst sizing in `wifi-qos-tbf`, hardened `rtl819x-hwnat` and `ac10-sysupgrade`, and added SquashFS `sh -n` + top-20 size auditing to maximize long-term `mtd2` headroom.

### Checks Requiring Physical Hardware After Flashing
Once you flash the latest verified `...-squashfs-sysupgrade.bin` on your Tenda AC10, run:
```bash
./scripts/verify-router.sh root@192.168.1.1
```
Physical hardware validation confirms:
- On-device SPI-NOR erase/write (`sysupgrade`) and JFFS2 `/overlay` config preservation across reboots
- Live 2.4 GHz (`wlan0`) + 5 GHz (`wlan1`) client association, encryption, and throughput
- Live ISP WAN DHCP / PPPoE dial-up, IPv6 Prefix Delegation (`wan6` / `wan_6`), and LAN client dual-stack routing
- Real-world `.local` mDNS browsing (`ubus call umdns browse`) and `Tenda-AC10.local` resolution from LAN clients
- Physical `blue:sys`/`blue:wifi` LEDs, Reset button, Gigabit switch ports (`0–3` LAN, `4` WAN), and `ac10-sysupgrade check` over HTTPS

---

## 2. Historical Physical-Hardware Bring-Up Baseline (`2026-12-07`)

Captured live on physical **Tenda AC10 (`tenda,ac10-vg`)** hardware (`root@192.168.1.1`) across both the **113-package LuCI + PPPoE + Firewall4** build and the **67-package Tier 2 Router** build (proving all hardware subsystems: SPI-NOR `BH25Q64`, `cs6c` `0x80A00000`, `sysupgrade` with `do_stage2` `0755`, factory MACs from `mtd0@0x20000`, `RTL8367RB-VB` VLAN `9`/`8` Gigabit switching, dual-band `RTL8197F`/`RTL8812FE` Wi-Fi, `blue:sys`/`blue:wifi` LEDs + E1 pinmux, Reset button, and IPv4/IPv6 routing):

| Subsystem | Verified Live Hardware Output (`2026-12-07`) | Status |
|---|---|---|
| **Board & Flash** | `tenda,ac10-vg`, 8 MB `BH25Q64` (`0x684017`), `/overlay` `2.0M` (`~1.9M` free) | **PASS** |
| **Memory (128 MB DDR2)** | `MemTotal: 123,540 KiB`, `50–55 MiB` available idle (`0 KiB` swap needed) | **PASS** |
| **Factory MACs (`mtd0@0x20000`)** | `br-lan`/`eth0` `:d0`, `eth0.8` `:d4`, `wlan0` (2.4G) `:d1`, `wlan1` (5G) `:d5` | **PASS** |
| **Switch (`RTL8367RB-VB`)** | VLAN `9` (`0 1 2 3 6t`, FID `0`), VLAN `8` (`4 6t`, FID `1`), Gigabit full-duplex | **PASS** |
| **Wi-Fi (`rtl8192cd`)** | `radio0` `2g/HT20/IN`, `radio1` `5g/VHT80/IN`, `psk2+ccmp`, both radios up | **PASS** |
| **LEDs & Reset Button** | `blue:sys` `[default-on]`, `blue:wifi` `[netdev]` (`0xB8000844 = 0x13E00008`), `gpio-4` active-low | **PASS** |
| **Dual-Stack & LuCI** | IPv4 + IPv6 default routes, DNS resolution, `uhttpd` `:80`, `dropbear` `:22`, `sysupgrade -v -n` verified | **PASS** |
