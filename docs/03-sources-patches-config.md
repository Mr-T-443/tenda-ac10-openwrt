# 03 — Sources, Patches, Package Selection & Flash Optimization

This document records every upstream source, patch, package addition, and justified removal for the **Tenda AC10 (`RTL8197F-VG`, 8 MB `BH25Q64`)** production dual-stack OpenWrt firmware.

---

## 1. Upstream Sources & Compatibility Strategy

Because `rtl819x/rtl8197f` is an out-of-tree target built around **Linux `6.18`** (`KERNEL_PATCHVER:=6.18` in `rastral-null/openwrt-ts7022`), OpenWrt `main` (which tracks Linux `6.18`) is the compatible upstream branch (OpenWrt `25.12` tracks Linux `6.12`).

| Component | Repository | Monthly CI (`latest`) | Pinned Fallback (`versions.sh`) |
|---|---|---|---|
| **OpenWrt Core** | `https://github.com/openwrt/openwrt.git` | `main` HEAD (gated on `kernel-6.18`) | `c943fbc8b7ceb5f01c05da382a099eb99f75f883` (`6.18.68`) |
| **Packages Feed** | `openwrt/packages.git` | `master` HEAD | `e25cf0dccfcb25656b72f7f4e69868ee5e84da3c` |
| **LuCI Feed** | `openwrt/luci.git` | `master` HEAD | `00ed8fab65c7da9ed720dbdf524ddca5b6d310fe` |
| **RTL819x Base Overlay** | `rastral-null/openwrt-ts7022.git` | Pinned (`ac3debf`) | `ac3debffc148f6e986d90aa6bb17bd9c53ac6fe9` |
| **Tenda AC10 Overlay** | This repository (`overlay/`) | Applied on top of base | Applied on top of base |

---

## 2. Resilient Upstream Patching (`scripts/apply-upstream-patches.py`)

Instead of relying on a fragile monolithic `git apply`, `scripts/apply-upstream-patches.py` applies and verifies each required upstream hook independently (skipping already-upstreamed fixes while failing loudly if any required anchor disappears):

| Target File | Modification & Purpose |
|---|---|
| `include/package.mk` | Enables `$(TOPDIR)/feeds-patches/<PKG_NAME>/*.patch` so feed packages (`luci-mod-network`) can be patched cleanly without mutating feed git checkouts. |
| `package/network/config/netifd/files/lib/netifd/utils.uc` | Guards against the `ucode 2026-07-09` EOF infinite-loop bug in `handler_load()` on older commits; automatically skips cleanly when upstream OpenWrt already includes the `while ((line = f.read("line")) != null)` fix. |
| `package/network/utils/iwinfo/Makefile` | Adds `wext` to `BACKENDS` when `CONFIG_TARGET_rtl819x` is set (required by vendor `kmod-rtl8192cd`). |
| `tools/Makefile` | Registers host tool `tools/cvimg` for Realtek `cs6c` firmware headers. |
| `include/feeds.mk` | Removes the dead `%U/targets/%S/packages/packages.adb` entry (`downloads.openwrt.org` does not host out-of-tree `rtl819x/rtl8197f` kmods). |

---

## 3. Kernel & Feed Patches

- **Kernel (`target/linux/rtl819x/patches-6.18/`):**
  - Base `openwrt-ts7022` patches: `0002` (Realtek MIPS targets), `0003` (`spi-sheipa`), `0005`/`0006` (PCIe for `RTL8812FE`), `486` (TS-7022 flash), `720` (`rtl819x-eth` + HWNAT), `737` (`rtl8192fe` hooks), `738` (MIPS DMA exports), `739` (kexec usercopy).
  - **Tenda AC10 patch `487-bohong-bh25q64-skip-sfdp.patch`:** Registers Boya/Bohong `BH25Q64` (`0x684017`, 8 MB) with `SPI_NOR_SKIP_SFDP` to prevent `spi-sheipa` SFDP hang.
- **Feed Patch (`feeds-patches/luci-mod-network/100-rx23302-wireless-rtl8192cd.patch`):** Adds full `rtl8192cd` encryption, 802.11ac, auto-channel, country code, and advanced radio controls to LuCI Wireless UI. Verified early during CI before full compilation (`make package/feeds/luci/luci-mod-network/prepare`).

---

## 4. Package Selection Rationale (`overlay/target/linux/rtl819x/ac10_vg.diffconfig`)

### Baseline Retained (Official OpenWrt Router Defaults for `rtl819x/rtl8197f`)
- **Core system & upgrade:** `base-files`, `busybox`, `dropbear`, `fstools`, `fwtool`, `logd`, `mtd`, `netifd`, `procd`, `uci`, `uclient-fetch`, `libustream-mbedtls`, `ca-bundle`, `urandom-seed`, `urngd`, `swconfig`.
- **IPv4/IPv6 Routing, Firewall & DHCP:** `dnsmasq`, `firewall4`, `nftables-json`, `kmod-nft-offload`, `odhcp6c`, `odhcpd-ipv6only`.
- **PPPoE WAN:** `ppp`, `ppp-mod-pppoe`, `kmod-ppp`, `kmod-pppoe`, `kmod-pppox`, `kmod-slhc`, `kmod-lib-crc-ccitt`.
- **Hardware & Wi-Fi:** `kmod-leds-gpio`, `kmod-gpio-button-hotplug`, `kmod-rtl8192cd`, `rtlmib`, `wifi-scripts`.

### Purposeful Additions
| Package(s) | Requirement Fulfilled |
|---|---|
| `luci-light`, `luci-base`, `luci-app-firewall`, `luci-proto-ipv6`, `luci-proto-ppp`, `luci-mod-admin-full`, `uhttpd*`, `rpcd*`, `libiwinfo*` | Complete Web UI for IPv4/IPv6, PPPoE, Wi-Fi (WEXT), firewall, and seamless LuCI `sysupgrade` (omits only `luci-app-package-manager`). |
| `umdns` + `/etc/umdns/openwrt-services.json` | Full mDNS / `.local` resolution and automatic LAN service discovery (`_http._tcp`, `_ssh._tcp`). |
| `tc-tiny`, `kmod-sched-core`, `kmod-sched-act-police`, `kmod-ifb` + `/usr/sbin/wifi-qos-tbf` | Lightweight per-SSID / per-interface traffic shaping (`TBF` + `fq_codel` egress, low-CPU ingress `police`, optional `--ifb`). |
| `/usr/sbin/ac10-sysupgrade` + `/etc/ac10-release` | GitHub-Releases firmware update check, SHA-256 + `sysupgrade -T` verification, config-preserving upgrade & version rollback. |

### Justified Removals & Flash Optimizations (8 MB SPI-NOR / 128 MB DDR2)
| Setting / Removal | Technical Justification |
|---|---|
| `# CONFIG_PACKAGE_apk-mbedtls is not set`, `# CONFIG_PACKAGE_luci-app-package-manager is not set`, `# CONFIG_PACKAGE_zlib is not set`, `# CONFIG_SIGNED_PACKAGES is not set`, `# CONFIG_SIGNATURE_CHECK is not set` | Official `downloads.openwrt.org` publishes no `rtl819x/rtl8197f` kmod/target repository; all required packages are built directly into SquashFS and updated atomically via verified GitHub Releases (`LuCI` / `ac10-sysupgrade`). Removes dead-weight runtime `apk`, `usign`, `openwrt-keyring`, and `zlib` while keeping `uclient-fetch` + `libustream-mbedtls` + `ca-bundle` for HTTPS upgrades. |
| `# CONFIG_DROPBEAR_LEGACY_COMPAT is not set`, `# CONFIG_MBEDTLS_DES_C/CMAC_C/NIST_KW_C/PSK/SECP256K1/SECP521R1 is not set` | Removes obsolete/weak SSH (CBC/3DES/SHA-1) and unused TLS algorithms while retaining full modern TLS 1.2 + TLS 1.3 (`AES-GCM`, `ECDHE-RSA/ECDSA`, `P-256`/`P-384`/`X25519`) for GitHub HTTPS — improves security and increases `mtd2` flash headroom. |
| `CONFIG_LUCI_JSMIN=y`, `CONFIG_LUCI_CSSTIDY=y`, `CONFIG_LUCI_UTMIN=y` | Ensures LuCI JS, CSS, and ucode templates remain minified across upstream builds. |
| `# CONFIG_PACKAGE_zram-swap is not set`, `# CONFIG_PACKAGE_kmod-zram is not set`, `# CONFIG_KERNEL_SWAP is not set` | Hardware has `128 MB` DDR2 with `>50 MiB` free idle and `0 KiB` swap usage in live testing; removing swap saves both `mtd1` kernel space and `mtd2` rootfs space. |
| `# CONFIG_PACKAGE_ustp is not set` | Spanning Tree Protocol daemon is unnecessary on a single-switch home/SOHO router and saves flash + runtime RAM. |
| `CONFIG_TARGET_SQUASHFS_BLOCK_SIZE=1024` + `-Os` / `MIPS16` / `GC_SECTIONS` / `SSTRIP` | Maximizes SquashFS compression ratio so the full router + LuCI + PPPoE + mDNS + `tc` stack fits comfortably inside `mtd2` (`3,648 KiB`) with healthy headroom for future monthly snapshots. |
| `CONFIG_KERNEL_DEVMEM=y` + `CONFIG_BUSYBOX_CONFIG_DEVMEM=y` | Required by `/etc/init.d/rx23302-led` (`START=95`) to restore GPIO E1 pinmux (`0xB8000844`) for the `blue:wifi` LED after `kmod-rtl8192cd` probe. |
