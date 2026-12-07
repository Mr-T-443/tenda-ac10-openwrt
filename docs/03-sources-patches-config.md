# 03 — Exact Sources, Feeds, Patches, Packages & Build Configuration

Everything required to reproduce the exact `r35727-82e2e4f492` / Linux `6.18.41` firmware is pinned in [`versions.sh`](../versions.sh) and stored under [`overlay/`](../overlay/) and [`patches/`](../patches/).

---

## 1. Pinned Source Repositories & Commits

| Component | Repository | Pinned Revision |
|---|---|---|
| **OpenWrt Core** | `https://github.com/openwrt/openwrt.git` | `82e2e4f492d58b5b6afaf5b55d8286c58da9c224` (`r35727-82e2e4f492`, Linux `6.18.41`) |
| **Packages Feed** | `https://git.openwrt.org/feed/packages.git` | `712ee13a837449fd91b5279048303d3a790d691b` |
| **LuCI Feed** | `https://git.openwrt.org/project/luci.git` | `4c0a4eda5ea17f9e81fc860366d7d04ce3c21b8e` |
| **RTL819x Base Overlay** | `https://github.com/rastral-null/openwrt-ts7022.git` | `04eda80` (`Add CI workflow for Makefile`) |
| **Tenda AC10 Overlay** | This repository (`overlay/` + `patches/`) | Applied on top of `openwrt-ts7022@04eda80` |

### Target & Subtarget Definition
- **Target:** `rtl819x` (`ARCH=mipsel`, `KERNEL_PATCHVER=6.18`, `FEATURES=squashfs gpio ramdisk`)
- **Subtarget:** `rtl8197f` (`CPU_TYPE=24kc`, `FEATURES+=small_flash`)
- **Device Profile:** `tenda_ac10_vg` (`SUPPORTED_DEVICES := tenda,ac10-vg`)
- **Default Target Packages (`target/linux/rtl819x/Makefile`):** `kmod-leds-gpio`, `kmod-gpio-button-hotplug`, `kmod-rtl8192cd`, `rtlmib`
- **Package Manager:** Disabled at runtime (`# CONFIG_PACKAGE_apk-mbedtls is not set`) in the Tier 2 lean profile (`downloads.openwrt.org` has no `rtl819x/rtl8197f` repository; packages are compiled directly into SquashFS)

---

## 2. Upstream OpenWrt Patch (`patches/openwrt-upstream.patch`)

Applied to OpenWrt `82e2e4f492d58b5b6afaf5b55d8286c58da9c224` via `git apply`:

| File Patched | Purpose |
|---|---|
| `include/package.mk` | Enables `$(TOPDIR)/feeds-patches/<PKG_NAME>/*.patch` so pinned feed packages (like `luci-mod-network`) can be patched without mutating feed git checkouts. |
| `package/network/config/netifd/files/lib/netifd/utils.uc` | Fixes two bugs in `handler_load()` on `ucode 2026-07-09`: (1) `while (!f.error())` looped infinitely at EOF burning 100% CPU when a wireless handler was present; (2) shared module-global `f.error()` silently skipped loading subsequent wireless handlers. Replaced with `for (;;) { let line = f.read("line"); if (!length(line)) break; ... }`. |
| `package/network/utils/iwinfo/Makefile` | Adds `wext` to `BACKENDS` when `CONFIG_TARGET_rtl819x` is set, because the Realtek `rtl8192cd`/`rtl8192fe` driver uses WEXT instead of `nl80211`. |
| `tools/Makefile` | Registers host tool `tools/cvimg` for building Realtek `cs6c` firmware headers. |
| `include/feeds.mk` | Removes the dead per-target `%U/targets/%S/packages/packages.adb` entry from `/etc/apk/repositories.d/distfeeds.list` (official `downloads.openwrt.org` does not publish `rtl819x/rtl8197f` kmods). |

---

## 3. Kernel Patches (`target/linux/rtl819x/patches-6.18/`)

Nine kernel patches are applied to Linux `6.18.41`:

| Patch | Origin | Purpose |
|---|---|---|
| `0002-add-realtek-targets.patch` | `openwrt-ts7022` | Registers Realtek RTL819x MIPS machine support in Kconfig/Makefile. |
| `0003-spi-drivers.patch` | `openwrt-ts7022` | Adds Realtek `spi-sheipa` SPI controller driver. |
| `0005-pci-realtek.patch` | `openwrt-ts7022` | Adds RTL8197F PCIe host controller support (for `RTL8812FE` 5 GHz). |
| `0006-realtek-have-pci.patch` | `openwrt-ts7022` | Enables `HAVE_PCI` for RTL819x target. |
| `486-xm25qh128c-skip-sfdp.patch` | `openwrt-ts7022` | Skips SFDP for XMC `XM25QH128C` (used on TS-7022). |
| **`487-bohong-bh25q64-skip-sfdp.patch`** | **Tenda AC10 port** | **Adds Boya/Bohong manufacturer (`drivers/mtd/spi-nor/boya.c`) and `bh25q64` (JEDEC `0x684017`, 8 MB) with `SPI_NOR_SKIP_SFDP \| SECT_4K \| SPI_NOR_DUAL_READ \| SPI_NOR_QUAD_READ`. Prevents kernel hang on `spi-sheipa` when SFDP cmd `0x5A` is issued.** |
| `720-net-ethernet-add-rtl819x.patch` | `openwrt-ts7022` | Wires `rtl819x-eth` + internal switch + HWNAT into kernel network build. |
| `737-wlan-rtl8192fe.patch` | `openwrt-ts7022` | Kernel hooks for out-of-tree `kmod-rtl8192cd` (`RTK-8192FE-wlan-driver 3.8.0`). |
| `738-mips-export-dma-cache-ops.patch` | `openwrt-ts7022` | Exports MIPS DMA cache maintenance symbols needed by `kmod-rtl8192cd`. |

---

## 4. Userspace, LuCI & `iwinfo` Patches (From `openwrt-ts7022` Base)

- **`feeds-patches/luci-mod-network/100-rx23302-wireless-rtl8192cd.patch`:** Teaches LuCI Wireless UI to configure the `rtl8192cd` driver cleanly.
- **`package/network/utils/iwinfo/patches/200`–`206`:** WEXT backend extensions for `rtl8192cd` (assoclist, encryption, hwmodes, noise, UCI radio names, htmode/band/country, cached chip name).
- **`package/utils/rtlmib`:** Minimal `rtlmib` utility to read/write Realtek Wi-Fi driver MIB parameters via `ioctl`.
- **`tools/cvimg`:** Host utility producing 16-byte Realtek headers (`-e 0x80A00000 -b 0x30000 -s cs6c`).
- **`package/base-files/files/lib/upgrade/{stage2,do_stage2}`:** Custom RTL8197F sysupgrade scripts that remount `/mnt` and `/overlay` read-only without `umount -l` / `umount -a` (avoiding the MIPS JFFS2 busy-inode kernel oops). **`do_stage2` must retain mode `0755`.**

---

## 5. Tenda AC10 Overlay Files (`overlay/`)

Every Tenda AC10 customization compared to `openwrt-ts7022@04eda80` is recorded in [`patches/ac10-vs-ts7022.patch`](../patches/ac10-vs-ts7022.patch) and mirrored in [`overlay/`](../overlay/):

| File | Role |
|---|---|
| `target/linux/rtl819x/ac10_vg.diffconfig` | Canonical Tier 2 lean target diffconfig (MIPS16/24Kc size optimization, `1024` KiB SquashFS blocks, headless SSH-only, `swconfig`, `devmem`, `ccache`). |
| `target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts` | AC10 Device Tree (`128 MB` RAM, `115200` UART, 8 MB MTD map, `blue:sys`/`blue:wifi` LEDs, `reset` button, `RTL8367RB-VB` SMI GPIOs). |
| `target/linux/rtl819x/image/rtl8197f.mk` & `Makefile` | `Device/tenda_ac10_vg` definition (`IMAGE_SIZE := 5952k`, `cs6c`, `0x80A00000`, `ac10-full`, `ac10-tftp`). |
| `target/linux/rtl819x/patches-6.18/487-bohong-bh25q64-skip-sfdp.patch` | Bohong/Boya `BH25Q64` SPI-NOR driver entry with `SPI_NOR_SKIP_SFDP`. |
| `scripts/ac10-full-image.py` | Builds `full.bin` (`kernel` padded with `0xFF` to `0x240000` + checksummed `rootfs`), validating headers & partition bounds. |
| `scripts/ac10-tftp-image.py` | Builds monolithic single-segment `cs6c` `tftp-factory.bin`, enforcing `ram_end < 0x81000000` and `sum16 == 0`. |
| `target/linux/rtl819x/base-files/etc/board.d/02_network` | Maps AC10 switch ports (`0:lan 1:lan 2:lan 3:lan 4:wan 6t@eth0`), LAN `192.168.1.1/24`, WAN DHCP. |
| `target/linux/rtl819x/base-files/etc/uci-defaults/06_switch_vlan_ids` | Renumbers VLAN `1/2` -> `9/8` (FID `1` on WAN) and extracts `TENDA.lan_mac` + `wan_mac = lan_mac + 4` from `mtd0@0x20000`. |
| `target/linux/rtl819x/base-files/etc/uci-defaults/08-wireless-config` | Runs `/sbin/wifi config` after `kmodloader` loads `/proc/wlan0` & `/proc/wlan1`. |
| `target/linux/rtl819x/base-files/etc/uci-defaults/99-rx23302-leds` | Configures `blue:sys` (`default-on`) and `blue:wifi` (`netdev` on `wlan0`), enables `rx23302-led`. |
| `target/linux/rtl819x/base-files/etc/uci-defaults/05_enable_flow_offloading` | Enables software flow offloading (`flow_offloading=1`), leaves HWNAT opt-in (`flow_offloading_hw=0`). |
| `target/linux/rtl819x/base-files/etc/init.d/rx23302-led` | Re-asserts GPIO E1 pinmux (`0xB8000844 \|= 0x10000000`) at `START=95` before LED init (`START=96`). |
| `target/linux/rtl819x/base-files/lib/wifi/rtl8192cd.sh` | Sets default country `IN` and SSIDs `Tenda-AC10` (2.4G) / `Tenda-AC10-5G` (5G) for `tenda,ac10-vg`. |
| `target/linux/rtl819x/base-files/lib/netifd/wireless/rtl8192cd.sh` | Reads `TENDA.wlan0_mac` (5G) and `TENDA.wlan1_mac` (2.4G) from `mtd0@0x20000` by inspecting `phyBandSelect`. |
| `target/linux/rtl819x/base-files/lib/upgrade/platform.sh` | Adds `tenda,ac10-vg` (`0x240000`/`0x390000`, `cs6c`), plus `RAMFS_COPY_BIN="/usr/bin/fwtool"` and `RAMFS_COPY_DATA="/tmp/sysinfo/board_name"`. |
| `package/base-files/files/lib/upgrade/do_stage2` | Fixed executable permission (`0755`, was `0644`). |

---

## 6. Build Configuration Highlights (`ac10_vg.diffconfig` — Canonical Tier 2 Lean Profile)

Key compiler and feature options chosen to maximize flash headroom and RAM efficiency inside the 8 MB flash while keeping full routing, dual-band Wi-Fi, and Gigabit switch functionality:

- **Compiler / Size Optimization:**
  - `CONFIG_TARGET_OPTIMIZATION="-Os -pipe -mno-branch-likely -mips32r2 -mtune=24kc -fno-caller-saves -fno-plt"`
  - `CONFIG_USE_MIPS16=y`, `CONFIG_USE_GC_SECTIONS=y`, `CONFIG_USE_SSTRIP=y`, `CONFIG_SSTRIP_DISCARD_TRAILING_ZEROES=y`
  - `CONFIG_KERNEL_CC_OPTIMIZE_FOR_SIZE=y`, `CONFIG_ZLIB_OPTIMIZE_SPEED=y`, `CONFIG_TARGET_SQUASHFS_BLOCK_SIZE=1024`, `CONFIG_CCACHE=y`
- **Tier 1 & Tier 2 Trims:**
  - Tier 1 disabled: `apk-mbedtls`, `ca-bundle`, `libmbedtls`, `libustream-mbedtls`, `uclient-fetch`, `libuclient`, `zram-swap`, `kmod-zram`, `CONFIG_KERNEL_SWAP`
  - Tier 2 disabled (headless SSH-only, DHCP/Static WAN): `ppp*`, `kmod-ppp*`, `kmod-slhc`, `kmod-lib-crc-ccitt`, `luci*`, `uhttpd*`, `rpcd*`, `cgi-io`, `liblucihttp*`, `ucode-mod-html`, `ucode-mod-log`, `libiwinfo*`
- **Networking, Wi-Fi & Management Retained:** `dropbear`, `swconfig`, `firewall4` (`nftables` + `kmod-nft-offload`), `netifd`, `dnsmasq`, `odhcpd-ipv6only`, `odhcp6c`, `kmod-rtl8192cd`, `wifi-scripts`, `rtlmib`, `mtd`, `fwtool`
- **Hardware Helpers:** `CONFIG_NVMEM=y`, `CONFIG_KERNEL_DEVMEM=y`, `CONFIG_BUSYBOX_CONFIG_DEVMEM=y` (required by `/etc/init.d/rx23302-led`)

See [`reference/openwrt-rtl819x-rtl8197f-tenda_ac10_vg.manifest`](../reference/openwrt-rtl819x-rtl8197f-tenda_ac10_vg.manifest) for the complete list of all 67 installed packages and exact versions.
