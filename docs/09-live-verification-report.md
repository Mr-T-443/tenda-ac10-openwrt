# 09 — Live Hardware Verification Report

Captured directly from the Tenda AC10 (`root@192.168.1.1`) on **2026-12-07** after flashing `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin` (`56a598c6f741e40783df08f27eb4b4d5545ba9d7ce7e465661f62b863c7a3a39`) via live `sysupgrade -v -n`.

---

## Verification Matrix

| Subsystem | Expected | Verified Live Output | Status |
|---|---|---|---|
| **Kernel / Release** | OpenWrt `r35727-82e2e4f492`, Linux `6.18.41` | `Linux OpenWrt 6.18.41 #0 Tue Aug 11 11:58:52 2026 mips GNU/Linux` | **PASS** |
| **Board Identity** | `tenda,ac10-vg` | `tenda,ac10-vg` / `Tenda AC10 (RTL8197F-VG)` | **PASS** |
| **SPI-NOR `mtd1` (`kernel`)** | `74f0947f...cd603a` (matches `full.bin[:0x240000]`) | `74f0947ff6379db9a502fd9ad7b286a191124fd2d59787a13feacc127fcd603a` | **PASS** |
| **`/lib/upgrade/do_stage2`** | Mode `0755` (`-rwxr-xr-x`) | `-rwxr-xr-x 1 root root 937 Aug 11 11:58 /lib/upgrade/do_stage2` | **PASS** |
| **Factory LAN MAC** | `TENDA.lan_mac` (`:d0`) | `br-lan`, `eth0`, `eth0.9` = `50:2b:73:b4:6e:d0` | **PASS** |
| **Factory WAN MAC** | `lan_mac + 4` (`:d4`) | `eth0.8` = `50:2b:73:b4:6e:d4` | **PASS** |
| **Factory 2.4 GHz MAC** | `TENDA.wlan1_mac` (`:d1`) | `wlan0` = `50:2b:73:b4:6e:d1` | **PASS** |
| **Factory 5 GHz MAC** | `TENDA.wlan0_mac` (`:d5`) | `wlan1` = `50:2b:73:b4:6e:d5` | **PASS** |
| **Wi-Fi Country & SSIDs** | `IN`, `Tenda-AC10`, `Tenda-AC10-5G` | `radio0`: `2g/HT20/IN/Tenda-AC10`, `radio1`: `5g/VHT80/IN/Tenda-AC10-5G` | **PASS** |
| **LEDs** | `blue:sys` (`default-on`), `blue:wifi` (`netdev`) | `blue:sys` `brightness=1 [default-on]`, `blue:wifi` `brightness=1 [netdev]` | **PASS** |
| **Reset Button** | `gpio-4` active-low, `gpio_button_hotplug` | `gpio-4 (\|reset) in hi ACTIVE LOW`, bound to `devices/platform/keys` -> `/etc/rc.button/reset` | **PASS** |
| **Switch (`RTL8367RB-VB`)** | VLAN 9 (`0 1 2 3 6t`, fid 0), VLAN 8 (`4 6t`, fid 1) | `Chip 0x6367 ver 0x0020`, ports `3`, `4`, `6` up at `1000baseT full-duplex`, `0` FCS/symbol errors | **PASS** |
| **WAN DHCP & Internet** | IPv4 lease on `eth0.8` + IPv4/IPv6 reachability | `eth0.8` `192.168.5.122/24`, `1.1.1.1` `0%` loss (`8.0 ms`), `openwrt.org` IPv6 `0%` loss (`257.9 ms`) | **PASS** |
| **JFFS2 Overlay & Services** | `/dev/mtdblock3` RW + SSH `:22` + LuCI `:80` | `/overlay` `2.0M` (`132K` used, `1.9M` free); `0.0.0.0:22`, `:::22`, `0.0.0.0:80`, `:::80` listening | **PASS** |
| **ZRAM Swap** | 60 MiB `/dev/zram0` | `Adding 61436k swap on /dev/zram0. Priority:100` | **PASS** |

---

## Raw Live Verification Transcript (`2026-12-07 19:11 IST`)

```text
UPTIME:  13:41:28 up 7 min,  load average: 0.39, 0.44, 0.31
KERNEL: Linux OpenWrt 6.18.41 #0 Tue Aug 11 11:58:52 2026 mips GNU/Linux
BOARD:  tenda,ac10-vg / Tenda AC10 (RTL8197F-VG)
MTD1:   74f0947ff6379db9a502fd9ad7b286a191124fd2d59787a13feacc127fcd603a
DO_STAGE2: -rwxr-xr-x    1 root     root           937 Aug 11 11:58 /lib/upgrade/do_stage2
MACS:
  br-lan  50:2b:73:b4:6e:d0 (up)
  eth0    50:2b:73:b4:6e:d0 (unknown)
  eth0.9  50:2b:73:b4:6e:d0 (up)
  eth0.8  50:2b:73:b4:6e:d4 (up)
  wlan0   50:2b:73:b4:6e:d1 (unknown)
  wlan1   50:2b:73:b4:6e:d5 (unknown)
WIFI:
wireless.radio0.country='IN'
wireless.radio0.disabled='0'
wireless.default_radio0.ssid='Tenda-AC10'
wireless.radio1.country='IN'
wireless.radio1.disabled='0'
wireless.default_radio1.ssid='Tenda-AC10-5G'
LEDS:
  blue:sys: brightness=1 trigger=[default-on]
  blue:wifi: brightness=1 trigger=[netdev]
RESET:
 gpio-4   (                    |reset               ) in  hi ACTIVE LOW
 gpio-26  (                    |rtl8367-reset       ) out hi ACTIVE LOW
  driver: ../../../../devices/platform/keys
SWITCH:
	link: port:3 link:up speed:1000baseT full-duplex txflow rxflow auto
	link: port:4 link:up speed:1000baseT full-duplex txflow rxflow auto
	link: port:6 link:up speed:1000baseT full-duplex txflow rxflow 
VLAN 8:
	info: VLAN 8: Ports: '46t', members=0050, untag=0010, fid=1
	ports: 4 6t 
VLAN 9:
	info: VLAN 9: Ports: '01236t', members=004f, untag=000f, fid=0
	ports: 0 1 2 3 6t 
WAN & INTERNET:
    inet 192.168.5.122/24 brd 192.168.5.255 scope global eth0.8
2 packets transmitted, 2 packets received, 0% packet loss
round-trip min/avg/max = 7.500/7.997/8.495 ms
2 packets transmitted, 2 packets received, 0% packet loss
round-trip min/avg/max = 257.480/257.934/258.389 ms
SERVICES & OVERLAY:
tcp        0      0 0.0.0.0:80              0.0.0.0:*               LISTEN      
tcp        0      0 0.0.0.0:22              0.0.0.0:*               LISTEN      
tcp        0      0 :::80                   :::*                    LISTEN      
tcp        0      0 :::22                   :::*                    LISTEN      
/dev/mtdblock3            2.0M    132.0K      1.9M   6% /overlay
```
