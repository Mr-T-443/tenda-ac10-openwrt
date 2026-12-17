#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Live post-boot hardware verification script for Tenda AC10 Production Router (OpenWrt 6.18)
set -euo pipefail

ROUTER="${1:-root@192.168.1.1}"

echo "=== HOST mDNS CHECK ==="
getent hosts Tenda-AC10.local || echo "WARN: Tenda-AC10.local did not resolve from host (normal if mDNS not enabled on host)"

ssh -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$ROUTER" 'sh -s' <<'REMOTE'
echo "=== UPTIME, HOSTNAME, RELEASE, KERNEL & MEMORY ==="
cat /proc/sys/kernel/hostname
uptime
uname -a
cat /etc/openwrt_release
[ -f /etc/ac10-release ] && cat /etc/ac10-release
free

echo "=== BOARD & UPGRADE SCRIPTS ==="
echo "board_name: $(cat /tmp/sysinfo/board_name 2>/dev/null || echo UNKNOWN)"
echo "model:      $(cat /tmp/sysinfo/model 2>/dev/null || echo UNKNOWN)"
ls -l /lib/upgrade/do_stage2 /lib/upgrade/stage2 /lib/upgrade/platform.sh /usr/sbin/ac10-sysupgrade
sha256sum /dev/mtd1

echo "=== INTERFACES & FACTORY MACS ==="
for n in br-lan eth0 eth0.9 eth0.8 wlan0 wlan1; do
  [ -f "/sys/class/net/$n/address" ] && printf "%-8s %s (%s)\n" "$n" "$(cat /sys/class/net/$n/address)" "$(cat /sys/class/net/$n/operstate 2>/dev/null || echo ?)"
done

echo "=== SWITCH VLAN 9 (LAN 0 1 2 3 6t) & VLAN 8 (WAN 4 6t) ==="
swconfig dev switch0 show 2>/dev/null | grep -E 'link: port:|VLAN [89]:|ports:|fid:' || true

echo "=== IPv4 / IPv6 DUAL-STACK, DHCP, RA/PD & FIREWALL4 ==="
ip -br addr show dev br-lan 2>/dev/null || true
ip -br addr show dev eth0.8 2>/dev/null || true
ip -6 route show default 2>/dev/null || true
uci show firewall | grep -E 'flow_offloading|mtu_fix' || true
uci show network | grep -E 'ip6assign|reqprefix|proto=|device=' || true
uci show dhcp | grep -E 'dhcpv4|dhcpv6|ra=|ra_slaac|domain=' || true
nslookup openwrt.org 127.0.0.1 2>/dev/null | head -n 12 || true

echo "=== mDNS (.local) & LOCAL HOSTNAME DISCOVERY ==="
ps | grep -E 'umdns|dnsmasq|odhcpd|odhcp6c|uhttpd|rpcd|dropbear' | grep -v grep || true
ubus call umdns browse 2>/dev/null | head -n 40 || true

echo "=== WI-FI 2.4 GHz & 5 GHz (rtl8192cd) ==="
uci show wireless | grep -E 'country|ssid|disabled|band|channel|htmode|encryption' || true
grep -E 'phyBandSelect|dot11RegDomain|channel' /proc/wlan0/mib_rf /proc/wlan1/mib_rf 2>/dev/null || true

echo "=== PPPoE & tc QoS READINESS ==="
ls -l /usr/sbin/pppd /sbin/tc /usr/sbin/wifi-qos-tbf 2>/dev/null || true
find /lib/modules -name 'pppoe.ko' -o -name 'ppp_generic.ko' -o -name 'ifb.ko' -o -name 'sch_tbf.ko' -o -name 'act_police.ko' -o -name 'sch_ingress.ko' 2>/dev/null || true

echo "=== LEDS & E1 PINMUX ==="
devmem 0xB8000844 2>/dev/null || true
for l in blue:sys blue:wifi; do
  if [ -d "/sys/class/leds/$l" ]; then
    echo "$l: brightness=$(cat /sys/class/leds/$l/brightness) trigger=$(grep -o '\[[^]]*\]' /sys/class/leds/$l/trigger)"
  else
    echo "$l: MISSING"
  fi
done

echo "=== RESET BUTTON & SWITCH GPIOS ==="
grep -iE 'reset|blue:|rtl836' /sys/kernel/debug/gpio 2>/dev/null || true
echo "keys driver: $(readlink /sys/bus/platform/drivers/gpio-keys-polled/keys 2>/dev/null || echo NONE)"

echo "=== LUCI LISTENERS & STORAGE ==="
netstat -tulpn 2>/dev/null | grep -E ':80 |:22 |:53 |:67 |:546 |:547 |:5353 ' || true
df -h / /overlay /tmp
REMOTE
