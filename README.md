# Tenda AC10 (RTL8197F-VG) — OpenWrt 6.18 Dumb AP Firmware & Documentation

Complete, reproducible OpenWrt (`SNAPSHOT r35727-82e2e4f492`, Linux `6.18.41`) port, build overlay, recovery guide, and hardware verification documentation for the **Tenda AC10 (RTL8197F-VG)** with **8 MB Bohong/Boya `BH25Q64` SPI-NOR**, **128 MB DDR2**, **RTL8367RB-VB** 5-port Gigabit switch, and dual-band **RTL8197F (2.4 GHz) + RTL8812FE (5 GHz)** Wi-Fi.

> **Status:** Canonical **52-package Dumb AP + 5-Port Gigabit Switch + TBF QoS** profile (`ap_tenda` / `ap_tenda.local`) compiled from scratch and pre-flash verified (`2,080,770` B `rootfs.bin`, `1,615 KiB` free in `mtd2`, `1,979,426` B `kernel.bin`). Earlier 67-package Tier 2 Router and 113-package LuCI builds were also flashed and verified live on hardware (`2026-12-07`).

> **AI / LLM Contributors:** Start with [`AGENTS.md`](AGENTS.md) for all hardware invariants, flash limits, and historical pitfalls.

## Quick Hardware Summary

| Subsystem | Verified Hardware |
|---|---|
| **SoC / CPU** | Realtek `RTL8197F-VG`, MIPS 24Kc V8.5 (`mipsel_24kc`), 1 core |
| **RAM** | 128 MB DDR2 (ZRAM swap omitted; `zram-swap` optional) |
| **Flash** | 8 MB Bohong/Boya `BH25Q64` SPI-NOR (JEDEC `0x684017`, `SPI_NOR_SKIP_SFDP`) |
| **External Switch** | Realtek `RTL8367RB-VB` (Chip ID `0x6367`, Ver `0x0020`, `switch0` via bit-banged SMI) |
| **Switch Ports (Dumb AP)** | All 5 Gigabit RJ45 ports `0 1 2 3 4 6t` (VLAN `9`, FID `0`) -> `eth0.9` -> `br-lan` (`dhcp` + `lan6` `dhcpv6`, `ap_tenda.local` via `umdns`) |
| **2.4 GHz Wi-Fi** | SoC-integrated RTL8197F (`wlan0`, `HT20`, vendor `rtl8192cd`/`rtl8192fe`) |
| **5 GHz Wi-Fi** | PCIe `RTL8812FE` (`10ec:f812`, `wlan1`, `VHT80`, vendor `rtl8192cd`/`rtl8192fe`) |
| **QoS / Speed Limiting** | `tc-tiny`, `kmod-sched-core`, `kmod-ifb`, `/usr/sbin/wifi-qos-tbf` (per-SSID TBF + IFB; HWNAT/firewall4 stripped) |
| **LEDs & Button** | `blue:sys` (`gpio1 3` / E3), `blue:wifi` (`gpio1 1` / E1), `reset` (`gpio1 4` / E4, `gpio_button_hotplug`) |
| **UART Serial** | `115200 8N1` (`ttyS0`, `ns16550a` @ `0x18147000`) |
| **Bootloader** | Realtek boot release `v554` (`cs6c` image @ `0x30000`, RAM load `0x80A00000`, TFTP at `192.168.1.6`) |

## Documentation Map

| Document | Contents |
|---|---|
| [`AGENTS.md`](AGENTS.md) | Concise AI / LLM & engineer handoff: ground truth, hard hardware/build invariants, file map & fast commands |
| [`docs/01-hardware-and-flash.md`](docs/01-hardware-and-flash.md) | Hardware specifications, verified GPIO/SMI/LED/button pinout, UART, 8 MB MTD flash map, `mtd0@0x20000` factory config & MAC layout, `cs6c` bootloader internals |
| [`docs/02-build-environment.md`](docs/02-build-environment.md) | Fresh Ubuntu/Debian build environment setup, required packages, `ccache`/shared `dl/` layout, host reference versions |
| [`docs/03-sources-patches-config.md`](docs/03-sources-patches-config.md) | Pinned OpenWrt/feed/base commits, `openwrt-upstream.patch`, `487-bohong-bh25q64-skip-sfdp.patch`, WEXT `iwinfo` patches, `ac10_vg.diffconfig`, image pipeline |
| [`docs/04-reproducible-build.md`](docs/04-reproducible-build.md) | End-to-end automated & manual build steps, fast incremental rebuilds, artifact sizes/SHA-256 table, pre-flash verification checks |
| [`docs/05-flashing-upgrading-recovery.md`](docs/05-flashing-upgrading-recovery.md) | First-time TFTP bootloader install (`192.168.1.6`), UART serial console & recovery, SSH `sysupgrade`, `platform_do_upgrade` write order, failsafe & reset |
| [`docs/06-network-wifi-hardware-config.md`](docs/06-network-wifi-hardware-config.md) | RTL8367RB-VB + RTL8197F VLAN 9 Dumb AP architecture, factory MAC extraction, Wi-Fi (`IN` country, `rtl8192cd`), LEDs & E1 pinmux fix, reset button, `wifi-qos-tbf` speed limiting |
| [`docs/07-custom-fixes-and-findings.md`](docs/07-custom-fixes-and-findings.md) | Full engineering log of every fix, workaround, and hardware clue discovered during bring-up (SFDP hang, `0x80A00000`, SMI scan, `do_stage2` `0644` bug, JFFS2 oops, `utils.uc` hang) |
| [`docs/08-known-limitations-and-troubleshooting.md`](docs/08-known-limitations-and-troubleshooting.md) | Known limitations, security defaults to change immediately, and symptom-to-fix troubleshooting guide |
| [`docs/09-live-verification-report.md`](docs/09-live-verification-report.md) | Dumb AP pre-flash verification record plus live hardware verification logs captured on the Tenda AC10 |

## Repository Structure

```text
tenda-ac10-openwrt/
├── README.md
├── AGENTS.md                            # LLM / AI agent & engineer invariant reference
├── versions.sh                          # Pinned OpenWrt, feeds, and rtl819x base commits
├── docs/                                # Full topic-based documentation (01–09)
├── scripts/
│   ├── ac10-assemble-build.sh           # Idempotent canonical Dumb AP assembly & build script
│   ├── ac10-verify-artifacts.sh         # Automated pre-flash image, DTB & SquashFS verifier
│   ├── build-ac10.sh                    # Standalone reproducible firmware build
│   └── verify-router.sh                 # Live SSH hardware/network verification check (ap_tenda.local)
├── overlay/                             # Exact Tenda AC10 OpenWrt tree overlay files
│   ├── package/base-files/files/lib/upgrade/{do_stage2,stage2}
│   ├── scripts/{ac10-full-image.py,ac10-tftp-image.py}
│   └── target/linux/rtl819x/{ac10_vg.diffconfig,dts/,image/,patches-6.18/,base-files/}
├── patches/
│   ├── openwrt-upstream.patch           # Upstream OpenWrt patches (cvimg, wext, utils.uc, feeds)
│   └── ac10-vs-ts7022.patch             # Clean unified diff of AC10 changes vs openwrt-ts7022@04eda80
└── reference/
    ├── openwrt-rtl819x-rtl8197f-tenda_ac10_vg.manifest
    ├── profiles.json
    ├── feeds.buildinfo
    ├── version.buildinfo
    ├── sha256sums.txt
    └── legacy-ac10u-patch.py            # Historical AC10U binary-patch research script
```

## Quick Start (Rebuild From Scratch)

```bash
git clone git@github.com:Mr-T-443/tenda-ac10-openwrt.git
cd tenda-ac10-openwrt
./scripts/ac10-assemble-build.sh
./scripts/ac10-verify-artifacts.sh ./openwrt
```

The default `ac10_vg.diffconfig` builds the **Dumb AP + 5-port Gigabit Switch + TBF QoS** profile (`52` packages, hostname `ap_tenda` / `ap_tenda.local`, `2,080,770` B `rootfs.bin`, `1,615` KiB free in `mtd2`). See [`docs/02-build-environment.md`](docs/02-build-environment.md) for host prerequisites and [`docs/04-reproducible-build.md`](docs/04-reproducible-build.md) for build options and verification.

## Attribution & Upstream Base

This port builds on:
- [OpenWrt](https://github.com/openwrt/openwrt) (`82e2e4f492d58b5b6afaf5b55d8286c58da9c224`, Linux `6.18.41`)
- [rastral-null/openwrt-ts7022](https://github.com/rastral-null/openwrt-ts7022) (`04eda80`) for the `rtl819x/rtl8197f` Linux 6.18 target, vendor `rtl8192cd`/`rtl8192fe` driver integration, `iwinfo` WEXT patches, and `rtl819x` switch framework.
