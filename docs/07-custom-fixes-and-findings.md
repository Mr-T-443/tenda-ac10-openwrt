# 07 — Custom Modifications, Root-Cause Fixes & Hardware Findings

This engineering log documents every non-obvious bug, hardware discovery, and workaround solved during Tenda AC10 bring-up so none of this research ever needs to be repeated.

---

## 1. Bohong/Boya `BH25Q64` (`0x684017`) Kernel Hang on `spi-sheipa`
- **Clue / Symptom:** Booting Linux `6.18` on the AC10 hung during SPI-NOR probing.
- **Root Cause:** The AC10 uses a Bohong `BH25Q64` / Boya `BY25Q64` 8 MB flash chip (JEDEC ID `0x684017`). Realtek's `spi-sheipa` SPI controller does not support SFDP read commands (`0x5A`), hanging the bus when Linux `spi-nor` attempts SFDP auto-discovery on an unrecognized or SFDP-enabled flash.
- **Fix (`487-bohong-bh25q64-skip-sfdp.patch`):** Added `drivers/mtd/spi-nor/boya.c` registering `spi_nor_boya` with `.id = SNOR_ID(0x68, 0x40, 0x17)`, `.name = "bh25q64"`, `.size = SZ_8M`, and `.no_sfdp_flags = SPI_NOR_SKIP_SFDP | SECT_4K | SPI_NOR_DUAL_READ | SPI_NOR_QUAD_READ`.

---

## 2. Bootloader `cs6c` Load Address `0x80A00000` & RAM Overlap Invariant
- **Clue / Symptom:** Existing AC10U OpenWrt images (`vladisslav2011`) used `cs6c` RAM load address `0x80500000`, which failed to boot cleanly on the AC10's Realtek v554 bootloader.
- **Early Bootstrap Research (`reference/legacy-ac10u-patch.py`):** Before building Linux `6.18` from source, we validated the hypothesis by binary-patching an AC10U image to change `cs6c` start address from `0x80500000` -> `0x80A00000`, patching its legacy `m25p80` table for `0x684017`, relocating the loader argv table, and recomputing the 16-bit `sum16` checksum. That confirmed `0x80A00000` + `0x684017` booted cleanly on AC10 hardware.
- **Production Fix (`image/rtl8197f.mk`, `scripts/ac10-tftp-image.py`):**
  - Set `CVIMG_LOADER_START_ADDR := 0x80A00000`, `CVIMG_KERNEL_BURN_ADDR := 0x30000`, `CVIMG_CUSTOM_SIGNATURE := cs6c`.
  - Enforced `0x80A00000 + payload_len < 0x81000000` (`LZMA_TEXT_START_MAIN`) in `ac10-tftp-image.py` so the monolithic TFTP image can never collide with the self-relocating `lzma-loader`.

---

## 3. Single-Segment Monolithic `cs6c` TFTP Factory Image
- **Clue / Symptom:** Unlike TS-7022 (which uses dual `KM70` + `RM70` blocks), the Tenda AC10 Realtek v554 TFTP bootloader expects a single `cs6c` image burned starting at `0x30000` whose `sum16(payload) == 0`.
- **Fix (`scripts/ac10-tftp-image.py`):** Packages `cs6c header (16 B)` + `kernel_payload` + `0xFF pad` + `2-byte big-endian checksum fixup word at 0x23FFFE` + `SquashFS rootfs starting byte-exact at 0x240000` (which burns to flash `0x270000`).

---

## 4. Discovering External Switch `RTL8367RB-VB` SMI GPIOs via `/dev/mem`
- **Clue / Symptom:** The TS-7022 DTS SMI pins did not detect the AC10's external switch.
- **Discovery:** Performing a live `/dev/mem` bit-banged SMI scan on the running AC10 hardware probed `RTL8367RB-VB` (`Chip ID 0x6367`, `Version 0x0020`) on:
  - `SCK = &gpio1 24` (GPIO 56 / Port H0)
  - `SDA = &gpio1 23` (GPIO 55 / Port G7)
  - `RST = &gpio1 26` (GPIO 58 / Port H2, `GPIO_ACTIVE_LOW`)
  - `realtek,cpu-port = <6>`, `realtek,extif = <6 0 5 1 1 1 1 1 1 2>` (1000baseT full-duplex RGMII, `0` FCS/symbol errors).

---

## 5. Inverted Switch Port Numbering vs TS-7022 & Mandatory VLAN `9`/`8`
- **Finding:** On TS-7022, port `0` is WAN and `1–4` are LAN. On Tenda AC10, **port `4` is WAN (`pbmp 0xf0`) and ports `0–3` are LAN (`pbmp 0xef`)**.
- **Finding:** The internal RTL8197F switch (`rtl819x_eth.c`) only passes VLAN `9` (LAN) and VLAN `8` (WAN) between RGMII port `0` and CPU port `8`.
- **Fix:** Added a `tenda,ac10-vg` case to `etc/board.d/02_network` (`"0:lan" "1:lan" "2:lan" "3:lan" "4:wan" "6t@eth0"`) and enabled `tenda,ac10-vg` in `etc/uci-defaults/06_switch_vlan_ids` to renumber VLAN `1/2` -> `9/8` with `fid='1'` on VLAN `8`.

---

## 6. Tenda ASCII Factory Config (`mtd0@0x20000`) & Swapped Wi-Fi MAC Names
- **Finding:** `mtd0` at offset `0x20000` contains null-terminated ASCII `KEY=VALUE` strings instead of TS-7022's `H601` binary block.
- **Gotcha:** Tenda's factory keys are numbered opposite to Linux's `wlan0`/`wlan1`:
  - `TENDA.wlan0_mac` -> **5 GHz** (`HW_WLAN0_*`, Linux `wlan1`)
  - `TENDA.wlan1_mac` -> **2.4 GHz** (`HW_WLAN1_*`, Linux `wlan0`)
  - `TENDA.lan_mac` -> LAN (`eth0` / `br-lan`), with WAN = `lan_mac + 4`
- **Fix:** Updated `06_switch_vlan_ids` (Ethernet LAN/WAN MACs) and `lib/netifd/wireless/rtl8192cd.sh` (Wi-Fi MACs selected via `/proc/<ifname>/mib_rf` `phyBandSelect: 2`).

---

## 7. Wi-Fi LED (`blue:wifi`) Reclaimed by Radio Driver Pinmux
- **Finding:** `blue:wifi` (`&gpio1 1`, GPIO 33 / Port E1) stops responding after `kmod-rtl8192cd` probes because the Wi-Fi driver overwrites `BSP_PIN_MUX_SEL17` (`0xB8000844`).
- **Fix:** Enabled `tenda,ac10-vg` in `/etc/init.d/rx23302-led` (`START=95`) to re-assert `0xB8000844 |= 0x10000000` using BusyBox `devmem` right before `/etc/init.d/led` (`START=96`).

---

## 8. `sysupgrade` Silent Abort Caused by Non-Executable `do_stage2` (`0644`)
- **Clue / Symptom:** During live testing on `2026-12-07`, `sysupgrade -T` passed (`rc=0`) and `sysupgrade -n` disconnected SSH and rebooted the router, yet `/dev/mtd1` SHA-256 remained unchanged (still running the old firmware).
- **Root Cause:** `package/base-files/files/lib/upgrade/do_stage2` had mode `0644` (`-rw-rw-r--`) in the overlay tree (shown by `git diff --summary: mode change 100755 => 100644`). When `stage2` ran `exec /bin/busybox ash -c "/lib/upgrade/do_stage2"`, execution failed immediately before `platform_do_upgrade` could erase `kernel`, causing PID 1 exit/reboot back into the old flash.
- **Fix:**
  1. Restored `0755` (`chmod 755`) on `do_stage2` in both build trees and rebuilt `package/base-files` + `target/linux/install` (verified `-rwxr-xr-x` inside `squashfs-rootfs.bin`).
  2. Patched live router with `chmod 755 /lib/upgrade/do_stage2` before flashing; `sysupgrade -v -n` then erased and wrote flash cleanly on the first attempt.
  3. Added explicit `RAMFS_COPY_BIN="/usr/bin/fwtool"` and `RAMFS_COPY_DATA="/tmp/sysinfo/board_name"` to `platform.sh` as a belt-and-suspenders safeguard, and added explicit `chmod 755` in `scripts/build-ac10.sh`.

---

## 9. MIPS JFFS2 Busy-Inode Oops During `sysupgrade` (`stage2` / `do_stage2`)
- **Root Cause (inherited & retained from `openwrt-ts7022`):** Upstream `stage2` runs `umount -l /mnt` and `umount -l /overlay` while `upgraded` (PID 1) holds references to the old root, triggering `"VFS: Busy inodes after unmount of jffs2"` and a MIPS kernel oops before flash write.
- **Fix:** `stage2` remounts `/mnt` and `/overlay` read-only without lazy-unmounting, and `do_stage2` calls `reboot -f` directly without `umount -a`.

---

## 10. `netifd` 100% CPU Hang & Missing Wireless Handlers (`utils.uc`)
- **Root Cause:** On `ucode 2026-07-09`, `package/network/config/netifd/files/lib/netifd/utils.uc` checked `while (!f.error())` which spun forever on EOF and suffered from shared module-wide `f.error()` state skipping subsequent handlers.
- **Fix:** Patched in `patches/openwrt-upstream.patch` to break on `!length(line)`.

---

## 11. Factory-Fresh Wi-Fi Missing Until `uci-defaults/08-wireless-config`
- **Root Cause:** `/etc/init.d/boot` invokes `/sbin/wifi config` *before* `/sbin/kmodloader`, and `kmod-rtl8192cd` is not `mac80211` so it emits no `ieee80211` hotplug event.
- **Fix:** Added `tenda,ac10-vg` to `/etc/uci-defaults/08-wireless-config`, which runs after `kmodloader`, detects `/proc/wlan0` & `/proc/wlan1`, and generates `/etc/config/wireless`.

---

## 12. Empty `/proc/bus/input/devices` Is Expected for Reset Button
- **Finding:** Checking `/proc/bus/input/devices` after boot returns empty output even though the reset button works.
- **Explanation:** OpenWrt binds `gpio-keys-polled` to its lightweight `gpio_button_hotplug` module (`/sys/bus/platform/drivers/gpio-keys-polled/keys -> ../../../../devices/platform/keys`) rather than Linux `evdev`. Verify via `/sys/kernel/debug/gpio` (`gpio-4 (|reset) in hi ACTIVE LOW`) and `/etc/rc.button/reset`.
