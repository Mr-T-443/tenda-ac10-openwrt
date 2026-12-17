# 06 — Network, IPv4/IPv6, PPPoE, mDNS, Wi-Fi & QoS Configuration

This guide explains the default production router configuration on the **Tenda AC10 (`tenda,ac10-vg`)** and how to configure PPPoE, IPv6 PD, mDNS, Wi-Fi, and per-SSID `tc` speed limits.

---

## 1. Switch & VLAN Architecture (`RTL8367RB-VB` + Internal `RTL8197F`)

The internal RTL8197F switch (`rtl819x_eth.c`) only passes **VLAN `9` (LAN)** and **VLAN `8` (WAN)** between the external `RTL8367RB-VB` switch (`switch0`) and CPU port `6t`. `/etc/uci-defaults/06_switch_vlan_ids` maps ports automatically on first boot:

| Role | Switch VLAN | FID | `switch0` Ports | Linux Interface | Default L3 Config |
|---|---|---|---|---|---|
| **LAN** | `9` | `0` | `0 1 2 3 6t` | `eth0.9` -> `br-lan` | Static `192.168.1.1/24`, `ip6assign='60'`, DHCPv4 + DHCPv6/SLAAC/RA server |
| **WAN** | `8` | `1` | `4 6t` | `eth0.8` | `wan` (DHCPv4 or PPPoE) + `wan6` (DHCPv6, `reqaddress='try'`, `reqprefix='auto'`) |

> **Warning:** Never change switch VLAN IDs away from `9` (LAN) and `8` (WAN). Factory MACs are auto-populated from `mtd0@0x20000` (`TENDA.lan_mac` for LAN, `lan_mac + 4` for WAN).

---

## 2. Complete IPv4 & IPv6 Dual-Stack Operation

- **DHCPv4 & DNS (`dnsmasq`):** Serves `192.168.1.0/24` and resolves local hostnames under `.lan` alongside upstream DNS over IPv4 and IPv6.
- **DHCPv6, SLAAC, RA & Prefix Delegation (`odhcpd-ipv6only` + `odhcp6c`):**
  - `wan6` requests a delegated IPv6 prefix (`reqprefix='auto'`) from the ISP.
  - `lan` assigns `/60` (`ip6assign='60'`) and `odhcpd` advertises Router Advertisements (`ra='server'`, `ra_slaac='1'`, `managed-config`, `other-config`) + stateful DHCPv6 (`dhcpv6='server'`), handing out global IPv6 addresses and DNS to wired and wireless clients seamlessly.
- **Firewall (`firewall4` / `nftables`):**
  - Default OpenWrt `lan` -> `wan` forwarding with IPv4 NAT masquerading, IPv6 ICMPv6/DHCPv6 allow rules, and **Software Flow Offloading** enabled by default (`flow_offloading='1'`, `flow_offloading_hw='0'`) for high single-core MIPS NAT throughput while remaining compatible with `tc` shaping.

---

## 3. Complete PPPoE Setup (IPv4 + IPv6 Over PPPoE)

All PPPoE packages (`ppp`, `ppp-mod-pppoe`, `kmod-ppp`, `kmod-pppoe`, `luci-proto-ppp`) and WAN TCP MSS clamping (`mtu_fix='1'` in `05_enable_flow_offloading`) are built in.

### Via LuCI Web UI
1. Go to **Network -> Interfaces**, click **Edit** on **`wan`**.
2. Change **Protocol** to **PPPoE** and click **Switch protocol**.
3. Enter your ISP **PAP/CHAP username** and **PAP/CHAP password**.
4. Under **Advanced Settings**:
   - **Obtain IPv6-Address:** `Automatic` (`ipv6='auto'` — spawns `wan_6` automatically for IPv6 PD over PPPoE when supported by the ISP).
   - **LCP echo failure threshold / interval:** Defaults (`5` / `1`) handle automatic dead-peer detection and reliable reconnection.
   - **MTU:** `1492` (automatic; `firewall4` `mtu_fix='1'` clamps TCP MSS to `1452` IPv4 / `1432` IPv6 automatically).
5. Save & Apply. (If your ISP uses a WAN VLAN tag such as VLAN 35, configure it on the upstream ONT/bridge or check `switch0` constraints in [`docs/08-known-limitations-and-troubleshooting.md`](08-known-limitations-and-troubleshooting.md).)

### Via UCI (SSH)
```sh
uci set network.wan.proto='pppoe'
uci set network.wan.username='YOUR_ISP_USER'
uci set network.wan.password='YOUR_ISP_PASS'
uci set network.wan.ipv6='auto'
uci set network.wan.keepalive='5 5'
uci commit network
/etc/init.d/network reload
```

---

## 4. Complete Hostname & mDNS (`.local`) Support

- Default router hostname is **`Tenda-AC10`** (`Tenda-AC10.lan` via `dnsmasq`, `Tenda-AC10.local` via `umdns`).
- `umdns` listens on `lan` (`br-lan`, IPv4 + IPv6 multicast UDP 5353, auto-allowed by `umdns` procd firewall data) and advertises LuCI (`_http._tcp.local` `:80`) and SSH (`_ssh._tcp.local` `:22`) via `/etc/umdns/openwrt-services.json`.
- Inspect discovered LAN devices and services at any time:
  ```sh
  ubus call umdns browse
  ```

---

## 5. Dual-Band Wi-Fi (`rtl8192cd` / `rtl8192fe`)

- `radio0` (`wlan0`, 2.4 GHz `HT20`, default SSID `Tenda-AC10`) and `radio1` (`wlan1`, 5 GHz `VHT80`, default SSID `Tenda-AC10-5G`) are generated automatically on first boot (`08-wireless-config`) with factory MACs from `mtd0@0x20000` (`TENDA.wlan1_mac` for 2.4G, `TENDA.wlan0_mac` for 5G).
- Manage SSIDs, encryption (`WPA2-PSK`), channels, country code, 802.11w PMF, and multiple VAPs (`wlanX-va0..va2`) directly in **LuCI -> Network -> Wireless** (enabled by `100-rx23302-wireless-rtl8192cd.patch` + WEXT `libiwinfo`).
- **Security reminder:** Change the default blank `root` password and default Wi-Fi key (`1234567890`) immediately after first boot.

---

## 6. Lightweight Per-SSID / Per-Interface Speed Limiting (`wifi-qos-tbf`)

Built-in `tc-tiny`, `kmod-sched-core`, `kmod-sched-act-police`, and `kmod-ifb` power `/usr/sbin/wifi-qos-tbf`:

```sh
# Low-CPU mode (default): TBF+fq_codel egress (download) + tc ingress police (upload, zero IFB)
wifi-qos-tbf apply wlan0 32 16

# Optional IFB mode (smoother upload shaping on low upload caps like 8/1 or 16/4):
wifi-qos-tbf apply wlan0-va0 8 1 --ifb

# Inspect live qdisc & filter stats:
wifi-qos-tbf status wlan0

# Remove limits:
wifi-qos-tbf clear wlan0
```

> Keep **Hardware Flow Offloading** disabled (`flow_offloading_hw='0'`, the default) when using `tc` shaping so packets are not bypassed in ASIC.

---

## 7. LEDs & GPIO E1 Pinmux

- `blue:sys` (`default-on`), `blue:wifi` (`netdev` on `wlan0`). `/etc/init.d/rx23302-led` (`START=95`) restores GPIO E1 pinmux (`0xB8000844 |= 0x10000000`) before LED init (`START=96`).
