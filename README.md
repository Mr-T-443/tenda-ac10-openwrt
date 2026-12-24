# Tenda AC10 (RTL8197F-VG) — Production OpenWrt 6.18 Firmware & Automated CI Pipeline

Complete, reproducible, production-ready OpenWrt (Linux `6.18`) router firmware, overlay, automated monthly GitHub Actions build & release pipeline, seamless upgrade tooling, and hardware verification documentation for the **Tenda AC10 (`RTL8197F-VG`)** with **8 MB Bohong/Boya `BH25Q64` SPI-NOR**, **128 MB DDR2**, **RTL8367RB-VB** 5-port Gigabit switch, and dual-band **RTL8197F (2.4 GHz) + RTL8812FE (5 GHz)** Wi-Fi.

> **AI / LLM Contributors:** Start with [`AGENTS.md`](AGENTS.md) for all hardware invariants, flash limits, and engineering findings.

## Production Feature Matrix

| Capability | Implementation |
|---|---|
| **Dual-Stack IPv4 / IPv6** | Native IPv4 + IPv6 (`dnsmasq`, `odhcpd-ipv6only`, `odhcp6c`, `firewall4`/`nftables`, Software Flow Offloading), DHCPv4, DHCPv6, SLAAC, RA, and IPv6 Prefix Delegation (`lan` `ip6assign=60`, `wan6` `reqprefix=auto`). |
| **Hostname & mDNS (`.local`)** | `umdns` integrated with `dnsmasq` for local `.lan` + `.local` resolution and automatic service discovery (advertising LuCI HTTP `:80` and Dropbear SSH `:22` via `/etc/umdns/openwrt-services.json`). |
| **Dual-Band Wi-Fi** | 2.4 GHz (`RTL8197F`, `wlan0`, `HT20`) + 5 GHz (`RTL8812FE`, `wlan1`, `VHT80`) via `kmod-rtl8192cd`, `rtlmib`, WEXT `libiwinfo`, patched LuCI wireless UI, and factory MAC extraction (`mtd0@0x20000`). |
| **Complete PPPoE Support** | `ppp`, `ppp-mod-pppoe`, `kmod-ppp`, `kmod-pppoe`, `luci-proto-ppp`, automatic `wan` `mtu_fix=1` TCP MSS clamping for 1492 MTU, LCP auto-reconnect, and IPv6-over-PPPoE PD. |
| **Lightweight QoS / Speed Limiting** | `tc-tiny`, `kmod-sched-core`, `kmod-sched-act-police`, `kmod-ifb`, and `/usr/sbin/wifi-qos-tbf` (`TBF` + `fq_codel` egress + low-CPU ingress `police`, with optional `--ifb`). |
| **Web UI & Seamless Upgrades** | Full LuCI (`System -> Backup / Flash Firmware`) preserving network, Wi-Fi, PPPoE, and firewall configs, plus `/usr/sbin/ac10-sysupgrade` GitHub-Releases updater & rollback CLI. |
| **Automated Monthly Releases** | GitHub Actions workflow (`.github/workflows/build-firmware.yml`) builds the latest upstream OpenWrt `main` (`6.18`) snapshot on the **first Monday of every month** (plus manual `workflow_dispatch`), validates all flash/DTB/SquashFS invariants, and publishes verified GitHub Releases. |

## Quick Hardware Summary

| Subsystem | Verified Hardware |
|---|---|
| **SoC / CPU** | Realtek `RTL8197F-VG`, MIPS 24Kc V8.5 (`mipsel_24kc`), 1 core |
| **RAM** | 128 MB DDR2 (`~121 MiB` usable by Linux; swap omitted to save flash) |
| **Flash** | 8 MB Bohong/Boya `BH25Q64` SPI-NOR (JEDEC `0x684017`, `SPI_NOR_SKIP_SFDP`) |
| **External Switch** | Realtek `RTL8367RB-VB` (Chip ID `0x6367`, Ver `0x0020`, `switch0` via bit-banged SMI) |
| **Switch Ports (Router)** | Ports `0 1 2 3 6t` -> VLAN `9` (FID `0`, `eth0.9` -> `br-lan`, `192.168.1.1/24`); Port `4 6t` -> VLAN `8` (FID `1`, `eth0.8` -> `wan` / `wan6`) |
| **LEDs & Button** | `blue:sys` (`gpio1 3` / E3), `blue:wifi` (`gpio1 1` / E1 + pinmux restore), `reset` (`gpio1 4` / E4) |
| **UART Serial** | `115200 8N1` (`ttyS0`, `ns16550a` @ `0x18147000`) |
| **Bootloader** | Realtek boot release `v554` (`cs6c` image @ `0x30000`, RAM load `0x80A00000`, TFTP at `192.168.1.6`) |

## Downloading & Upgrading Firmware

Pre-built, CI-verified firmware images (`sysupgrade.bin`, `tftp-factory.bin`, `SHA256SUMS`, `.manifest`, build metadata) are published under **[GitHub Releases](https://github.com/Mr-T-443/tenda-ac10-openwrt/releases)**.

- **Upgrade via LuCI Web UI:** Open `http://192.168.1.1` (or `http://Tenda-AC10.local`) -> **System -> Backup / Flash Firmware**, upload `...-squashfs-sysupgrade.bin`, verify SHA-256, and keep **Keep settings** checked.
- **Upgrade or Rollback via Router SSH (`ac10-sysupgrade`):**
  ```sh
  ac10-sysupgrade check
  ac10-sysupgrade list
  ac10-sysupgrade upgrade          # upgrades to latest release, preserving config
  ac10-sysupgrade upgrade <tag>    # roll back or jump to a specific release
  ```
- **First-Time Install / Unbrick (Realtek TFTP `192.168.1.6`):** Flash `...-squashfs-tftp-factory.bin` (see [`docs/05-flashing-upgrading-recovery.md`](docs/05-flashing-upgrading-recovery.md)).

## Automated & Local Builds

All heavy compilation runs on **GitHub Actions** (`.github/workflows/build-firmware.yml`):
- **Scheduled:** Runs on the **first Monday of every month** (04:00 UTC) against the latest upstream OpenWrt `main` (`6.18`) snapshot.
- **Manual:** Trigger via **Actions -> Build & Release Tenda AC10 OpenWrt Firmware -> Run workflow** (`latest` or `pinned` baseline, optional custom release tag).
- **Zero Bad Releases:** Builds only publish to GitHub Releases if upstream kernel `6.18` compatibility, patch checks, compilation, and every pre-flash check in `scripts/ac10-verify-artifacts.sh` pass.

To run locally on Ubuntu/Debian:
```bash
./scripts/ac10-assemble-build.sh                     # pinned known-good baseline
OPENWRT_REF=latest ./scripts/ac10-assemble-build.sh  # latest upstream OpenWrt main
```

## Documentation Map

| Document | Contents |
|---|---|
| [`AGENTS.md`](AGENTS.md) | Concise AI / LLM & engineer handoff: ground truth, hard hardware/build invariants, file map & fast commands |
| [`docs/01-hardware-and-flash.md`](docs/01-hardware-and-flash.md) | Hardware specifications, verified GPIO/SMI/LED/button pinout, UART, 8 MB MTD flash map, `mtd0@0x20000` factory MAC layout, `cs6c` bootloader internals |
| [`docs/02-build-environment.md`](docs/02-build-environment.md) | Fresh Ubuntu/Debian build environment setup & host prerequisites |
| [`docs/03-sources-patches-config.md`](docs/03-sources-patches-config.md) | Upstream sources, resilient patcher, kernel/LuCI/iwinfo patches, package additions/removals & flash optimization rationale |
| [`docs/04-reproducible-build.md`](docs/04-reproducible-build.md) | Automated GitHub Actions CI/CD, manual builds, and pre-flash verification checks |
| [`docs/05-flashing-upgrading-recovery.md`](docs/05-flashing-upgrading-recovery.md) | First-time TFTP install, LuCI & `ac10-sysupgrade` upgrades, ASU compatibility notes, rollback, UART recovery & clean-install criteria |
| [`docs/06-network-wifi-hardware-config.md`](docs/06-network-wifi-hardware-config.md) | VLAN 9/8 switch architecture, IPv4/IPv6 dual-stack, PPPoE setup, mDNS (`.local`), Wi-Fi (`rtl8192cd`), LEDs, `wifi-qos-tbf` |
| [`docs/07-custom-fixes-and-findings.md`](docs/07-custom-fixes-and-findings.md) | Engineering log of every hardware bug and root-cause fix solved during bring-up |
| [`docs/08-known-limitations-and-troubleshooting.md`](docs/08-known-limitations-and-troubleshooting.md) | Known limitations, security hardening, upgrade caveats & troubleshooting playbook |
| [`docs/09-live-verification-report.md`](docs/09-live-verification-report.md) | Automated CI validation scope vs. physical-hardware verification records |

## License & Attribution

Repository license: **`GPL-2.0-only`** (see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE)).

### Reusing This Repository
If you fork, redistribute, publish firmware images based on this repo, or reuse its overlays, patches, or CI scripts, please preserve all copyright and license notices (required under GPL-2.0) and credit **Mr-T-443** with a link to [`Mr-T-443/tenda-ac10-openwrt`](https://github.com/Mr-T-443/tenda-ac10-openwrt) and any issues or discussions you reference.

### Attribution & Upstream Base
- **[OpenWrt](https://github.com/openwrt/openwrt)** (`main` Linux `6.18` branch), [`openwrt/packages`](https://github.com/openwrt/packages), and [`openwrt/luci`](https://github.com/openwrt/luci).
- **[`rastral-null/openwrt-ts7022`](https://github.com/rastral-null/openwrt-ts7022)** (`GPL-2.0`) — `rtl819x/rtl8197f` Linux `6.18` target, vendor `rtl8192cd`/`rtl8192fe` driver integration, `iwinfo` WEXT patches, LuCI `rtl8192cd` patch, HWNAT/switch framework, and `transerv_ts7022` DTS base.
- **[`sowarden/hh71vm-openwrt`](https://github.com/sowarden/hh71vm-openwrt)** (`GPL-2.0`, commit `8881e78`) — base for `overlay/target/linux/rtl819x/base-files/lib/netifd/wireless/rtl8192cd.sh`.
