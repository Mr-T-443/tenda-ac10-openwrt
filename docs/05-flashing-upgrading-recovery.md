# 05 — Firmware Flashing, Seamless Upgrades, Rollback & Recovery

This guide covers first-time installation, seamless upgrades via LuCI or `ac10-sysupgrade`, Attended Sysupgrade (ASU) compatibility, rollback, and recovery for the **Tenda AC10 (`RTL8197F-VG`)**.

> **Safety Warning:** Never power off or unplug the router while SPI-NOR flash is being erased or written. Always keep a verified copy of `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin` on your PC for bootloader TFTP recovery.

---

## 1. Routine Upgrades via LuCI Web UI (Recommended)

Use **`openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin`** from [GitHub Releases](https://github.com/Mr-T-443/tenda-ac10-openwrt/releases).

1. Download `...-squashfs-sysupgrade.bin` and `SHA256SUMS` from the release page and verify the checksum locally.
2. Open LuCI at `http://192.168.1.1` (or `http://Tenda-AC10.local`) -> **System -> Backup / Flash Firmware**.
3. Under **Flash new firmware image**, click **Flash image...** and select the `sysupgrade.bin` file.
4. Confirm the displayed SHA-256 checksum matches `SHA256SUMS`.
5. Keep **Keep settings and retain the current configuration** checked to preserve:
   - Network / VLAN 9 & 8 settings and factory MACs
   - Wi-Fi SSIDs, channels, and passphrases
   - PPPoE credentials, MTU, and IPv6 PD settings
   - Firewall rules, port forwards, DHCP leases, and custom scripts in `/etc/sysupgrade.conf`
6. Click **Continue** and wait ~90 seconds for flash write and reboot. All built-in packages (`luci`, `umdns`, `ppp`, `tc-tiny`, `wifi-qos-tbf`, `ac10-sysupgrade`) live in SquashFS and remain present automatically after every upgrade.

---

## 2. Seamless One-Command Upgrades & Rollbacks (`ac10-sysupgrade`)

### Why Upstream Attended Sysupgrade (ASU) Is Not Used Directly
OpenWrt's public Attended Sysupgrade server (`sysupgrade.openwrt.org` / `luci-app-attendedsysupgrade`) only builds official mainline OpenWrt targets. Because `rtl819x/rtl8197f` (`tenda_ac10_vg`) is an out-of-tree Linux `6.18` target with custom kernel patches (`BH25Q64`), DTS, and `cs6c` image packaging, upstream ASU returns `404` / unsupported target.

### Our Built-In Equivalent: `/usr/sbin/ac10-sysupgrade`
To deliver an equivalent, safe upgrade workflow tailored to our custom firmware, every release ships `/usr/sbin/ac10-sysupgrade` (backed by HTTPS `uclient-fetch` + `ca-bundle` + `Mr-T-443/tenda-ac10-openwrt` GitHub Releases):

```sh
# 1. Compare installed build (/etc/ac10-release) against latest GitHub Release
ac10-sysupgrade check

# 2. List recent verified releases available for upgrade or rollback
ac10-sysupgrade list

# 3. Download, verify SHA-256 + sysupgrade -T, and upgrade (preserving all settings)
ac10-sysupgrade upgrade

# 4. Roll back to any previous GitHub Release tag (preserving settings)
ac10-sysupgrade upgrade v2026.12.17-28cd9397

# 5. Clean factory-default upgrade (wipes overlay config)
ac10-sysupgrade upgrade latest --clean
```

Every previous verified release is permanently preserved on GitHub Releases (CI refuses to overwrite existing release tags) so manual rollback via LuCI or `ac10-sysupgrade upgrade <old-tag>` is always available.

---

## 3. When a Clean Installation Is Required

Preserving settings (`Keep settings` / `sysupgrade -v`) is supported across all compatible **Production Router** releases. Perform a **clean install** (uncheck *Keep settings* in LuCI, or run `sysupgrade -v -n` / `ac10-sysupgrade upgrade --clean`) in these cases:

1. **Migrating from the older 52-package Dumb AP profile (`ap_tenda`):** Dumb AP configs bridged all 5 ports on VLAN `9` with no `wan`/`wan6` or `firewall4` zones. A clean install allows `02_network`, `05_enable_flow_offloading`, and `06_switch_vlan_ids` to generate the 4-LAN + 1-WAN dual-stack router configuration cleanly.
2. **Switching from stock Tenda firmware or a different OpenWrt partition layout.**
3. **Major upstream UCI schema breaking changes** (explicitly flagged in the GitHub Release Notes if any occur).

> **Upgrading From Legacy Pre-Fix Builds (`do_stage2` `0644` bug):** If upgrading from a very old build where `/lib/upgrade/do_stage2` was not executable, run `chmod 755 /lib/upgrade/do_stage2` before running `sysupgrade` (`ac10-sysupgrade` checks and fixes this automatically).

---

## 4. First-Time Install / Unbrick via Realtek Bootloader TFTP (`192.168.1.6`)

Use **`openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin`** (never `sysupgrade.bin`).

1. Connect your PC to any **LAN** port (`0–3`) and configure static IP `192.168.1.2/24`.
2. Enter `<RealTek>` TFTP mode: hold the physical **Reset** button while powering on (or press `ESC` on `115200 8N1` UART) until `192.168.1.6` responds to `ping`.
3. Upload the factory TFTP image:
   ```bash
   busybox tftp -p \
     -l openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin \
     -r ac10_618.bin \
     192.168.1.6
   ```
4. Wait ~60–90 seconds for flash burn and reboot. Because `mtd0` (`0x000000–0x030000`) is read-only and never erased, bootloader TFTP recovery remains intact even after an interrupted flash.

---

## 5. How `platform_do_upgrade` Writes Flash Safely

1. **`stage2`:** Pivots to ramfs and remounts `/mnt` and `/overlay` read-only without `umount -l` (avoids the MIPS Linux `6.18` JFFS2 busy-inode kernel oops).
2. **`platform_do_upgrade`:** Strips `fwtool` metadata -> erases `kernel` (`mtd1`) first (so power loss can never boot a mismatched kernel+rootfs) -> writes `rootfs` (`mtd2`) -> writes `kernel` (`mtd1`) last -> erases `rootfs_data` (`mtd3`).
3. **`platform_copy_config`:** When keeping settings, writes `sysupgrade.tgz` into clean `rootfs_data` via `mtd jffs2write`, unpacked automatically on next boot.
4. **`do_stage2` (`0755`):** Issues `reboot -f` cleanly.
