# 08 — Known Limitations, Security Notes & Troubleshooting

---

## 1. Known Limitations & Design Constraints

1. **No Official Upstream `apk` Target/Kmod Repository:**
   `downloads.openwrt.org` does not build packages for `rtl819x/rtl8197f`. Any additional kernel modules (`kmod-*`) must be selected in `ac10_vg.diffconfig` and compiled into the firmware image.
2. **8 MB SPI-NOR Flash Budget:**
   - `kernel` (`mtd1`, 2.25 MiB): `~370 KiB` free (`1,979,426` B used, including `sched-core` + `ifb` kmods).
   - `rootfs` (`mtd2`, 3.56 MiB): `1,615 KiB` free (`2,080,770` B used) in the 52-package Dumb AP + TBF QoS build (compared to `1,147 KiB` in the 67-package Tier 2 router build and `~116 KiB` with full LuCI + `zram-swap`).
   - `rootfs_data` (`mtd3`, 2.00 MiB JFFS2): `~1.9 MiB` free after first boot (`128–132 KiB` used).
3. **Proprietary Realtek Wi-Fi Driver (`rtl8192cd` / WEXT):**
   - Uses Realtek's ported `RTK-8192FE-wlan-driver 3.8.0` via WEXT + `rtlmib` instead of upstream `mac80211`/`nl80211`.
   - `iw` (`nl80211`) does not control `wlan0`/`wlan1`, and `libiwinfo`/`luci` are stripped in the 52-package Dumb AP profile; use `uci show wireless`, `rtlmib`, and `/proc/wlan{0,1}/{sta_info,mib_rf}`.
   - Features like WPA3-SAE / 802.11s mesh are not supported by this vendor driver.
4. **Dumb AP L2 Bridge Mode (No Firewall / HWNAT / DHCP Server):**
   The canonical 52-package build strips `firewall4`, `nftables`, `dnsmasq`, `odhcpd`, and `rtl819x-hwnat` so all 5 ports act as a Gigabit switch + wireless AP bridged to an upstream router and `tc` TBF QoS (`/usr/sbin/wifi-qos-tbf`) sees all wireless packets. Note: BusyBox `ip` is used (`ip-tiny` omitted); verify `ip link add ... type ifb` on target if using IFB upload shaping.
5. **Fresh-Install Security Defaults:**
   Default `root` password is blank and default Wi-Fi key is `1234567890`. Always change both immediately after flashing ([`docs/06-network-wifi-hardware-config.md`](06-network-wifi-hardware-config.md)).
6. **Hardware Revision Specificity:**
   Only verified on **Tenda AC10 with `RTL8197F-VG`, 128 MB DDR2, 8 MB `BH25Q64`, `RTL8367RB-VB`, `RTL8812FE`**. Other AC10 revisions (e.g. AC10 v4 with different flash/switch/SoC) will not work with this DTS without adaptation.

---

## 2. Troubleshooting Playbook

### Symptom: `sysupgrade -n` Reboots Router, But Old Firmware Is Still Running
- **Cause:** `/lib/upgrade/do_stage2` on the currently running firmware is missing execute permissions (`0644` instead of `0755`).
- **Fix:**
  ```bash
  ssh root@ap_tenda.local 'ls -l /lib/upgrade/do_stage2; chmod 755 /lib/upgrade/do_stage2'
  ```
  Then re-upload `sysupgrade.bin` and re-run `sysupgrade -v -n /tmp/sysupgrade.bin`. Confirm the newly built rootfs has `-rwxr-xr-x` on `do_stage2` via `unsquashfs -ll`.

### Symptom: `sysupgrade -T` Fails With `Not a cs6c image` or `Firmware image is invalid`
- **Cause:** Wrong image file (e.g. uploading `tftp-factory.bin` or `full.bin` instead of `sysupgrade.bin`, which lacks the `fwtool` metadata trailer).
- **Fix:** Always use `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin` for `sysupgrade`, and `...-tftp-factory.bin` only for `<RealTek>` TFTP recovery.

### Symptom: `scp` Fails With `ash: /usr/libexec/sftp-server: not found`
- **Cause:** Modern OpenSSH `scp` defaults to SFTP, which is omitted to save flash space.
- **Fix:** Pass `-O` (legacy SCP protocol): `scp -O <file> root@ap_tenda.local:/tmp/`.

### Symptom: `REMOTE HOST IDENTIFICATION HAS CHANGED` on SSH After Flashing
- **Cause:** Dropbear regenerates host keys after `sysupgrade -n` / `firstboot`.
- **Fix:** `ssh-keygen -R ap_tenda.local` (and the DHCP IP if connecting by IP).

### Symptom: No Ethernet Traffic / Upstream DHCP Fails After Editing Switch VLANs
- **Cause:** Switch VLAN ID was changed away from `9` (LAN) / `8` (WAN). The internal RTL8197F switch drops any frame not tagged VLAN `8` or `9` (`PVCR0=00090008`).
- **Fix:** In Dumb AP mode, keep all 5 ports + CPU (`0 1 2 3 4 6t`, FID `0`) on `switch0` **VLAN `9`** (`eth0.9` -> `br-lan`). (If reconfiguring as a router, use VLAN `9` `0 1 2 3 6t` FID `0` for LAN and VLAN `8` `4 6t` FID `1` for WAN.)

### Symptom: `blue:wifi` LED Stays Off Even When `wlan0` Is Up
- **Cause:** `/etc/init.d/rx23302-led` is disabled or `devmem` failed to re-assert GPIO E1 pinmux.
- **Fix:**
  ```bash
  /etc/init.d/rx23302-led enable
  /etc/init.d/rx23302-led start
  /etc/init.d/led restart
  ```

### Symptom: Garbled Output on `/dev/ttyUSB0`
- **Cause:** Wrong baud rate (older RTL8197F boards like RX23302 used `38400`, whereas AC10 uses `115200`).
- **Fix:** Connect with `picocom -b 115200 /dev/ttyUSB0` (or `stty -F /dev/ttyUSB0 115200 raw -echo`).

### Symptom: Router Bricked / Interrupted Flash / Won't Boot
- **Fix:** Enter `<RealTek>` TFTP recovery (`192.168.1.6`) and push `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin` ([`docs/05-flashing-upgrading-recovery.md`](05-flashing-upgrading-recovery.md)). Because `mtd0` (`boot`) is read-only and never touched by `sysupgrade`, bootloader TFTP/UART recovery remains intact.
