# 08 — Known Limitations, Upgrade Caveats & Troubleshooting

---

## 1. Known Limitations & Hardware Constraints

1. **Hardware Revision Specificity:**
   Verified only on **Tenda AC10 (`tenda,ac10-vg`) with `RTL8197F-VG`, 128 MB DDR2, 8 MB `BH25Q64`, `RTL8367RB-VB`, `RTL8812FE`**. Other AC10 revisions (e.g., AC10 v4 with different SoC/switch/flash) require a separate DTS and flash profile.
2. **8 MB SPI-NOR Flash Budget:**
   - `mtd1` (`kernel`, `2,304 KiB`), `mtd2` (`rootfs`, `3,648 KiB`), `mtd3` (`rootfs_data`, `2,048 KiB` JFFS2).
   - Every CI build enforces hard partition and `tftp-factory.bin` RAM (`< 0x81000000`) bounds before publishing a release.
3. **Out-of-Tree Target (`rtl819x/rtl8197f`):**
   - `downloads.openwrt.org` does not host `rtl819x` kernel modules (`kmod-*`) and upstream Attended Sysupgrade (`sysupgrade.openwrt.org`) does not support `tenda_ac10_vg`.
   - All needed `kmod-*` packages are compiled directly into SquashFS, and `/usr/sbin/ac10-sysupgrade` provides seamless HTTPS upgrades & rollbacks via GitHub Releases.
4. **Proprietary Realtek Wi-Fi Driver (`kmod-rtl8192cd` / WEXT):**
   - Uses `RTK-8192FE-wlan-driver 3.8.0` via WEXT + `rtlmib` rather than upstream `mac80211`/`nl80211`.
   - Supports AP mode (including multi-SSID VAPs `wlanX-va0..va2`), 802.11n/ac, and 802.11w PMF. Does **not** support WPA3-SAE, 802.11s mesh, or STA/client mode.
5. **Internal RTL8197F Switch VLAN Limitation (`9` & `8` only):**
   - The SoC internal switch forwards only VLAN `9` (LAN) and VLAN `8` (WAN) between the external `RTL8367RB-VB` switch and `eth0`. If your ISP requires an explicit 802.1Q VLAN tag on WAN (e.g., VLAN 35 for PPPoE), configure the VLAN tag on the ISP ONT/bridge or use an intermediate managed switch rather than changing `switch0` away from VLAN `8`.
6. **Fresh-Install Security Defaults:**
   Default `root` password is blank and default Wi-Fi passphrase is `1234567890`. Change both immediately via LuCI or SSH (`passwd`).

---

## 2. Automated CI Validation vs. Physical Hardware Testing

| Check Category | Validated Automatically in GitHub Actions? | Requires Physical Tenda AC10 Hardware? |
|---|---|---|
| Upstream Linux `6.18` presence & `apply-upstream-patches.py` hooks | **Yes** (hard gate) | No |
| LuCI `100-rx23302-wireless-rtl8192cd.patch` compatibility | **Yes** (early gate + SquashFS check) | No |
| Partition bounds (`mtd1`/`mtd2`/`full.bin`), `cs6c` headers, `sum16=0`, `ram_end < 0x81000000` | **Yes** (`ac10-verify-artifacts.sh`) | No |
| `fwtool` `tenda,ac10-vg` metadata & 18 compiled DTB hardware checks | **Yes** (`ac10-verify-artifacts.sh`) | No |
| SquashFS audit (`do_stage2` `0755`, `dnsmasq`, `odhcpd`, `pppd`, `umdns`, `fw4`, `luci`, `tc-tiny`, kmods) | **Yes** (`ac10-verify-artifacts.sh`) | No |
| On-device SPI-NOR flash erase/write (`sysupgrade`) & JFFS2 config preservation | No | **Yes** |
| Real-world 2.4/5 GHz RF stability, client association & throughput | No | **Yes** |
| Live ISP PPPoE dial-up, IPv6-PD delegation & MSS clamping under load | No | **Yes** |
| Physical LEDs (`blue:sys`/`blue:wifi`), Reset button & Gigabit switch ports | No | **Yes** (run `./scripts/verify-router.sh`) |

---

## 3. Troubleshooting Playbook

### `ac10-sysupgrade check` fails with download error
- Verify WAN internet connectivity, DNS (`nslookup api.github.com`), and system clock (`date` — TLS certificate validation fails if clock is far off before NTP syncs).

### `sysupgrade` reboots router, but old firmware is still running
- Cause: `/lib/upgrade/do_stage2` on the *currently running* firmware lacks `+x` (only affects very old pre-fix images).
- Fix: Run `chmod 755 /lib/upgrade/do_stage2` on the router before flashing.

### `scp` fails with `ash: /usr/libexec/sftp-server: not found`
- Pass `-O` (legacy SCP protocol): `scp -O <file> root@192.168.1.1:/tmp/`.

### PPPoE connects, but some HTTPS websites hang or fail to load
- Verify WAN MSS clamping is active: `uci show firewall | grep mtu_fix` should show `mtu_fix='1'` on the `wan` zone.

### `tc` / `wifi-qos-tbf` limits are ignored
- Ensure Hardware Flow Offloading is disabled (`uci get firewall.@defaults[0].flow_offloading_hw` should be `0`; Software Flow Offloading `flow_offloading='1'` is fine with per-interface `tc`).

### Router bricked or won't boot
- Hold **Reset** at power-on (or press `ESC` on `115200 8N1` UART) to enter `<RealTek>` TFTP mode (`192.168.1.6`) and push `...-squashfs-tftp-factory.bin`.
