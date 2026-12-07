# 09 — Verification Report (Dumb AP Pre-Flash + Live Hardware History)

---

## Current Canonical Build: 52-Package Dumb AP + 5-Port Gigabit Switch + TBF QoS (`ap_tenda`, `2026-12-08`)

Compiled from `ac10_vg.diffconfig` (`52` packages, `ap_tenda` / `ap_tenda.local`) and verified via `./scripts/ac10-verify-artifacts.sh` (**`ALL PRE-FLASH VERIFICATIONS PASSED`**, `RC=0`). Ready to flash via `sysupgrade -v -n` once the Tenda AC10 is brought back online (run `./scripts/verify-router.sh root@ap_tenda.local` after reboot).

| Verification Check | Verified Result | Status |
|---|---|---|
| **`sysupgrade.bin`** | `4,440,333` B (`SHA256: 496822b6df8fddc0d3fc88cde0122065a5b409de214ab3f119e5644e326cf6a9`), valid `fwtool` metadata (`tenda,ac10-vg`) | **PASS** |
| **`tftp-factory.bin`** | `4,440,066` B (`SHA256: f4d75e314821d0770ef966ada127e5519a0f995758db1f371b5e958a101865d4`), `cs6c` `0x80a00000`/`0x30000`, `sum16=0x0000`, `ram_end=0x80e3bff2 < 0x81000000` | **PASS** |
| **`kernel.bin` (`mtd1`)** | `1,979,426` B (`370 KiB` free in `2.25 MiB` `mtd1`), `sum16=0x0000` | **PASS** |
| **`rootfs.bin` (`mtd2`)** | `2,080,770` B (`1,615 KiB` free in `3.56 MiB` `mtd2`, `~44%` free), `hsqs` magic, `sum16=0x0000` | **PASS** |
| **Decompiled DTB** | All 18 checks passed (`128 MB` RAM, `115200` UART, 8 MB MTD map, `blue:sys`/`blue:wifi` LEDs, `reset` button, `RTL8367RB-VB` SMI GPIOs & RGMII 1000M) | **PASS** |
| **SquashFS Contents** | `02_network` (`0:lan..4:lan 6t@eth0`), `06_switch_vlan_ids` (`TENDA.lan_mac`, `hostname='ap_tenda'`, `reqprefix='no'`), `umdns`, `/sbin/tc` -> `/usr/libexec/tc-tiny`, `/usr/sbin/wifi-qos-tbf` (`0755`), `ifb`/`sch_tbf`/`sch_ingress`/`act_mirred`/`cls_u32` kmods, `do_stage2` (`0755`), `RAMFS_COPY_*` | **PASS** |
| **Trimmed Binaries** | Zero `fw4`, `nft`, `dnsmasq`, `odhcpd`, `rtl819x-hwnat`, `05_enable_flow_offloading`, `luci`, `uhttpd`, `rpcd`, `pppd`, `apk`, `libmbedtls`, `libiwinfo` | **PASS** |

---

## Live Hardware Verification Baseline (Tier 2 Lean Router Build, `2026-12-07`)

Captured directly from the Tenda AC10 (`root@192.168.1.1`) on **2026-12-07** after flashing the earlier **Tier 2 lean (headless SSH-only)** image `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin` (`38d002e6878084106bd2eecc3441caa242432175c97ae79b492163c3efe5ad87`) via live `sysupgrade -v -n`.

---

## Tier 2 Lean Live Verification Matrix

| Subsystem | Expected | Verified Live Output | Status |
|---|---|---|---|
| **Kernel / Release** | OpenWrt `r35727-82e2e4f492`, Linux `6.18.41` | `Linux OpenWrt 6.18.41 #0 Tue Aug 11 11:58:52 2026 mips GNU/Linux` (`up 24 min`, load `0.00, 0.00, 0.05`) | **PASS** |
| **Board Identity** | `tenda,ac10-vg` | `tenda,ac10-vg` / `Tenda AC10 (RTL8197F-VG)` | **PASS** |
| **SPI-NOR `mtd1` (`kernel`)** | `47b6ed78...4032ac` (matches Tier 2 `full.bin[:0x240000]`) | `47b6ed7816f027a566c767e488141283a4d21ee9e3cc6a64cdc3982ea44032ac` | **PASS** |
| **`/lib/upgrade/do_stage2`** | Mode `0755` (`-rwxr-xr-x`) | `-rwxr-xr-x 1 root root 937 Aug 11 11:58 /lib/upgrade/do_stage2` | **PASS** |
| **Factory LAN MAC** | `TENDA.lan_mac` (`:d0`) | `br-lan`, `eth0`, `eth0.9` = `50:2b:73:b4:6e:d0` | **PASS** |
| **Factory WAN MAC** | `lan_mac + 4` (`:d4`) | `eth0.8` = `50:2b:73:b4:6e:d4` | **PASS** |
| **Factory 2.4 GHz MAC** | `TENDA.wlan1_mac` (`:d1`) | `wlan0` = `50:2b:73:b4:6e:d1` | **PASS** |
| **Factory 5 GHz MAC** | `TENDA.wlan0_mac` (`:d5`) | `wlan1` = `50:2b:73:b4:6e:d5` | **PASS** |
| **Wi-Fi Country & SSIDs** | `IN`, `Tenda-AC10`, `Tenda-AC10-5G` | `radio0`: `2g/HT20/IN/Tenda-AC10`, `radio1`: `5g/VHT80/IN/Tenda-AC10-5G`, `psk2+ccmp`, both up | **PASS** |
| **LEDs & E1 Pinmux** | `blue:sys` (`default-on`), `blue:wifi` (`netdev`), `0xB8000844` | `blue:sys` `brightness=1 [default-on]`, `blue:wifi` `brightness=1 [netdev]`, `devmem 0xB8000844 = 0x13E00008` | **PASS** |
| **Reset Button** | `gpio-4` active-low, `gpio_button_hotplug` | `gpio-4 (\|reset) in hi ACTIVE LOW`, bound to `devices/platform/keys` -> `/etc/rc.button/reset` | **PASS** |
| **Switch (`RTL8367RB-VB`)** | VLAN 9 (`0 1 2 3 6t`, fid 0), VLAN 8 (`4 6t`, fid 1) | `VLAN 9: 0 1 2 3 6t (fid=0)`, `VLAN 8: 4 6t (fid=1)`, Gigabit full-duplex | **PASS** |
| **WAN IPv4/IPv6 & DNS** | DHCPv4/v6 on `eth0.8`, local DNS + connectivity | `eth0.8` `192.168.5.125/24`, IPv6 default routes active, `nslookup openwrt.org 127.0.0.1` IPv4+IPv6 OK, `1.1.1.1` `0%` loss (`7.57–8.09 ms`) | **PASS** |
| **JFFS2 Overlay & Services** | `/dev/mtdblock3` RW + headless listeners only | `/overlay` `2.0M` (`128.0K` used, `1.9M` free, `6%`); only `dropbear` (`:22`), `dnsmasq` (`:53/:67`), `odhcp6c` (`:546`), `odhcpd` (`:547`) | **PASS** |
| **Trimmed Daemons** | No `uhttpd`, `rpcd`, `pppd`, `apk`, or `zram` | All absent (`SwapTotal: 0 kB`, zero HTTP/RPC listeners) | **PASS** |

---

## Before vs. After Resource Comparison (Live Router Measurements)

Comparison between the earlier **113-package LuCI + ZRAM** image (`sysupgrade.bin` SHA-256 `56a598c6f741e40783df08f27eb4b4d5545ba9d7ce7e465661f62b863c7a3a39`) and the **67-package canonical Tier 2 lean (headless SSH-only)** image (`38d002e6878084106bd2eecc3441caa242432175c97ae79b492163c3efe5ad87`):

| Resource | 113-Package LuCI Build | 67-Package Tier 2 Lean | Improvement |
|---|---:|---:|---:|
| **`kernel.bin` (`mtd1`)** | `1,979,170` B (`371` KiB free) | `1,964,258` B (`385` KiB free) | **`-14,912` B** (`+14` KiB free) |
| **`rootfs.bin` (`mtd2`)** | `3,616,770` B (`116` KiB free) | `2,560,002` B (`1,147` KiB free) | **`-1,056,768` B (`-1,032` KiB)** |
| **`MemTotal` (visible to Linux)** | `123,492` KiB | `123,540` KiB | **`+48` KiB** (smaller kernel w/o `SWAP`) |
| **RAM `used` (idle)** | `38,316` KiB | `35,992` KiB | **`-2,324` KiB** |
| **RAM `free` (idle)** | `65,840` KiB | `71,888` KiB | **`+6,048` KiB** |
| **RAM `available` (idle)** | `50,780` KiB | `55,000` KiB | **`+4,220` KiB** |
| **`/overlay` (`mtd3`) used** | `132.0` KiB (`1.9` MiB free) | `128.0` KiB (`1.9` MiB free) | `-4.0` KiB |
| **Swap (`zram0`)** | `61,436` KiB (`0` KiB used) | Disabled (`0` KiB) | Removed overhead |

---

## Raw Live Verification Transcript (`2026-12-07 21:58 IST`, Tier 2 Lean)

*(Public ISP IPv6 prefix redacted to RFC 3849 `2001:db8:.../64`.)*

```text
UPTIME:  16:28:50 up 24 min,  load average: 0.00, 0.00, 0.05
KERNEL: Linux OpenWrt 6.18.41 #0 Tue Aug 11 11:58:52 2026 mips GNU/Linux
BOARD: tenda,ac10-vg | Tenda AC10 (RTL8197F-VG)
MTD1_SHA256: 47b6ed7816f027a566c767e488141283a4d21ee9e3cc6a64cdc3982ea44032ac
DO_STAGE2: -rwxr-xr-x    1 root     root           937 Aug 11 11:58 /lib/upgrade/do_stage2
--- FREE ---
              total        used        free      shared  buff/cache   available
Mem:         123540       35992       71888         284       15660       55000
Swap:             0           0           0
--- DF ---
Filesystem                Size      Used Available Use% Mounted on
overlayfs:/overlay        2.0M    128.0K      1.9M   6% /
/dev/mtdblock3            2.0M    128.0K      1.9M   6% /overlay
tmpfs                    60.3M    252.0K     60.1M   0% /tmp
--- INTERFACES ---
  br-lan  50:2b:73:b4:6e:d0 (up)
  eth0    50:2b:73:b4:6e:d0 (unknown)
  eth0.9  50:2b:73:b4:6e:d0 (up)
  eth0.8  50:2b:73:b4:6e:d4 (up)
  wlan0   50:2b:73:b4:6e:d1 (unknown)
  wlan1   50:2b:73:b4:6e:d5 (unknown)
--- WIRELESS UCI ---
wireless.radio0.band='2g'
wireless.radio0.htmode='HT20'
wireless.radio0.country='IN'
wireless.radio0.disabled='0'
wireless.default_radio0.device='radio0'
wireless.default_radio0.ssid='Tenda-AC10'
wireless.default_radio0.encryption='psk2+ccmp'
wireless.radio1.band='5g'
wireless.radio1.htmode='VHT80'
wireless.radio1.country='IN'
wireless.radio1.disabled='0'
wireless.default_radio1.device='radio1'
wireless.default_radio1.ssid='Tenda-AC10-5G'
wireless.default_radio1.encryption='psk2+ccmp'
--- LEDS & E1 PINMUX ---
0x13E00008
  blue:sys: brightness=1 trigger=[default-on]
  blue:wifi: brightness=1 trigger=[netdev]
--- SWCONFIG ---
VLAN 9:
	info: VLAN 9: Ports: '01236t', members=004f, untag=000f, fid=0
	fid: 0
	ports: 0 1 2 3 6t 
VLAN 8:
	info: VLAN 8: Ports: '46t', members=0050, untag=0010, fid=1
	fid: 1
	ports: 4 6t 
--- WAN IPv4/IPv6 ---
eth0.8: 192.168.5.125/24
default from 2001:db8:4ea9:8d6c::/64 via fe80::2eb:d8ff:fecc:93d0 dev eth0.8 metric 512
--- LISTENERS ---
tcp  0.0.0.0:22 / :::22  (dropbear)
tcp  127.0.0.1:53 / 192.168.1.1:53 / 192.168.5.125:53 / ::1:53  (dnsmasq)
udp  0.0.0.0:67 (dnsmasq), :::546 (odhcp6c), :::547 (odhcpd)
TRIMMED_DAEMONS_ABSENT_OK
```

---

## Historical Reference: Earlier 113-Package LuCI + ZRAM Build (`2026-12-07 19:11 IST`)

Prior to Tier 1/Tier 2 trimming, the full 113-package build (`sysupgrade.bin` SHA-256 `56a598c6f741e40783df08f27eb4b4d5545ba9d7ce7e465661f62b863c7a3a39`, `mtd1` `74f0947ff6379db9a502fd9ad7b286a191124fd2d59787a13feacc127fcd603a`) was also flashed and verified live on hardware (`uhttpd` `:80`, `dropbear` `:22`, `zram0` `61436 KiB`, `eth0.8` `192.168.5.122/24`, IPv4 `8.0 ms` and IPv6 `257.9 ms` `0%` loss).
