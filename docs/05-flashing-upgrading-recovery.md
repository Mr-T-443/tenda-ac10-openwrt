# 05 — Firmware Flashing, Upgrading & Recovery

This guide covers first-time installation, routine `sysupgrade`, UART serial recovery, and factory reset for the Tenda AC10 (`RTL8197F-VG`).

> **Safety Warning:** Never power off or unplug the router while SPI-NOR flash is being erased or written. Always keep a copy of `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin` on your host for recovery.

---

## 1. First-Time Install / Unbrick via Realtek Bootloader TFTP (`192.168.1.6`)

Use **`openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin`** (single-segment monolithic `cs6c` image).

### Step 1: Configure Host Ethernet
Connect your PC to any **LAN** port (`0–3`) on the Tenda AC10 and set a static IP in `192.168.1.0/24` (not `.1` and not `.6`):
```bash
sudo ip addr replace 192.168.1.2/24 dev <LAN_IFACE>
sudo ip link set <LAN_IFACE> up
```

### Step 2: Enter `<RealTek>` Bootloader TFTP Mode
- **With UART serial (`picocom -b 115200 /dev/ttyUSB0`):** Power on the router and press `ESC` during the boot countdown to reach the `<RealTek>` prompt (TFTP server starts listening on `192.168.1.6`).
- **Without UART:** Hold the physical **Reset** button while powering on the router until the bootloader enters TFTP recovery mode on `192.168.1.6`.

Verify connectivity:
```bash
ping -c 2 192.168.1.6
```

### Step 3: Push `tftp-factory.bin` Over TFTP
```bash
busybox tftp -p \
  -l openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin \
  -r ac10_618.bin \
  192.168.1.6
```

Wait for the transfer to finish, the bootloader to burn flash at `0x30000`, and the router to reboot automatically (~60–90 seconds). On first boot, OpenWrt formats `mtd3` (`rootfs_data`) as JFFS2 and executes `/etc/uci-defaults/*`.

### Step 4: Erase Stale Overlay (If Switching From Stock or Another Partition Layout)
Once OpenWrt boots and SSH is reachable at `192.168.1.1`:
```bash
ssh-keygen -R 192.168.1.1
ssh root@192.168.1.1 'firstboot -y && reboot'
```

---

## 2. Routine Firmware Upgrade via `sysupgrade` (SSH or LuCI)

Use **`openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin`**.

### Via SSH (Recommended — Includes Checksum & Dry-Run Verification)
```bash
IMG="openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin"
LOCAL_SHA="$(sha256sum "$IMG" | awk '{print $1}')"

# 1. Upload with legacy SCP (-O, Dropbear does not enable SFTP by default)
scp -O "$IMG" root@192.168.1.1:/tmp/sysupgrade.bin

# 2. Verify SHA-256 and validate image metadata/magic/offset
ssh root@192.168.1.1 "
  REMOTE_SHA=\$(sha256sum /tmp/sysupgrade.bin | awk '{print \$1}')
  test '$LOCAL_SHA' = \"\$REMOTE_SHA\" && echo 'SHA256_OK'
  sysupgrade -T /tmp/sysupgrade.bin && echo 'SYSUPGRADE_T_OK'
"

# 3. Flash:
#    Keep settings:       sysupgrade -v /tmp/sysupgrade.bin
#    Clean factory flash: sysupgrade -v -n /tmp/sysupgrade.bin
ssh root@192.168.1.1 'sysupgrade -v -n /tmp/sysupgrade.bin' || true
```

Wait ~90 seconds for the flash erase/write and fresh JFFS2 initialization, then refresh the SSH host key and verify:
```bash
ssh-keygen -R 192.168.1.1
./scripts/verify-router.sh root@192.168.1.1
```

### Via LuCI Web UI
1. Open the LuCI web interface at `192.168.1.1` (port 80) -> **System** -> **Backup / Flash Firmware**.
2. Click **Flash image...** and upload `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin`.
3. Verify the displayed SHA-256 checksum matches your build output.
4. Keep or uncheck **Keep settings and retain the current configuration**, then click **Continue**.

---

## 3. How `platform_do_upgrade` Writes Flash Safely

Implemented in `overlay/target/linux/rtl819x/base-files/lib/upgrade/platform.sh` + `do_stage2` + `stage2`:

1. **`stage2` (`switch_to_ramfs`):** Pivots to `/tmp/root` ramfs and remounts `/mnt` and `/overlay` read-only **without** calling `umount -l` (prevents the MIPS Linux `6.18` kernel oops `"VFS: Busy inodes after unmount of jffs2"`).
2. **Metadata Strip:** `fwtool -q -t -i /dev/null "$img"` strips the trailing fwtool JSON metadata.
3. **Erase `kernel` (`mtd1`) first:** Immediately invalidates any old kernel so a power loss can never leave a mismatched old kernel + new rootfs (bootloader drops cleanly to TFTP/UART recovery).
4. **Write `rootfs` (`mtd2`):** `dd if="$img" bs=4096 skip=576 | mtd write - rootfs` (`576 * 4096 = 0x240000`).
5. **Write `kernel` (`mtd1`) last:** `dd if="$img" bs=4096 count=576 | mtd write - kernel`.
6. **Erase `rootfs_data` (`mtd3`):** `mtd erase rootfs_data` (and if keeping config, `platform_copy_config` writes `sysupgrade.tgz` into `rootfs_data` via `mtd jffs2write`).
7. **`do_stage2`:** Calls `reboot -f` (skipping `umount -a` for the same JFFS2 safety reason).

> **Upgrading From Older Pre-Fix Builds:** If upgrading from an older build where `/lib/upgrade/do_stage2` accidentally had mode `0644`, run `ssh root@192.168.1.1 'chmod 755 /lib/upgrade/do_stage2'` before invoking `sysupgrade`.

---

## 4. UART Serial Console & Bootloader Recovery

- **Serial Settings:** `115200 baud, 8N1, no flow control` (`picocom -b 115200 /dev/ttyUSB0`).
- **Interrupt Bootloader:** Press `ESC` immediately at power-on to enter `<RealTek>`.
- **Preferred Recovery:** Use TFTP (`192.168.1.6`) with `tftp-factory.bin` while watching progress on UART.
- **RAM-Booting `initramfs` (Diagnostics Without Touching Flash):**
  `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-initramfs-kernel.bin` is linked with `LZMA_TEXT_START_INITRAMFS = 0x82000000`. It can be uploaded into RAM via `<RealTek>` (`XMOD` / TFTP RAM load) and jumped to (`J 0x82000000` or via its `cs6c` entry point) without overwriting SPI-NOR.

---

## 5. Reset Button & Failsafe Mode

Handled by `/etc/rc.button/reset` (non-TS-7022 branch, active on `tenda,ac10-vg`):

| Press Duration | Action |
|---|---|
| **Short press (< 1 s)** | Clean `sync && reboot` |
| **Long press (>= 5 s)** | LEDs enter failsafe state, then `factoryreset -y && reboot` (erases JFFS2 overlay) |

### OpenWrt Failsafe Mode
If you misconfigure networking or firewall:
1. Power on the AC10 and watch `blue:sys` LED.
2. When `blue:sys` blinks rapidly during preinit failsafe wait, press the **Reset** button.
3. Connect to `192.168.1.1` via SSH (`root@192.168.1.1`, no password), run `mount_root`, fix `/etc/config/*` (or run `firstboot -y`), and `reboot -f`.
