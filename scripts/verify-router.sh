#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Live post-boot verification script for Tenda AC10 Dumb AP (OpenWrt 6.18, ap_tenda)
set -euo pipefail

ROUTER="${1:-root@ap_tenda.local}"

echo "=== HOST mDNS CHECK ==="
getent hosts ap_tenda.local || echo "WARN: ap_tenda.local did not resolve via mDNS (try passing root@<DHCP_IP>)"

ssh -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$ROUTER" 'sh -s' <<'REMOTE'
echo "=== UPTIME, HOSTNAME, KERNEL & MEMORY ==="
cat /proc/sys/kernel/hostname
uptime
uname -a
cat /etc/openwrt_release
free

echo "=== BOARD & UPGRADE SCRIPTS ==="
echo "board_name: $(cat /tmp/sysinfo/board_name 2>/dev/null || echo UNKNOWN)"
echo "model:      $(cat /tmp/sysinfo/model 2>/dev/null || echo UNKNOWN)"
ls -l /lib/upgrade/do_stage2 /lib/upgrade/stage2 /lib/upgrade/platform.sh
sha256sum /dev/mtd1

echo "=== INTERFACES & FACTORY MACS ==="
for n in br-lan eth0 eth0.9 wlan0 wlan1; do
  [ -f "/sys/class/net/$n/address" ] && printf "%-8s %s (%s)\n" "$n" "$(cat /sys/class/net/$n/address)" "$(cat /sys/class/net/$n/operstate 2>/dev/null || echo ?)"
done

echo "=== WIRELESS ==="
uci show wireless | grep -E 'country|ssid|disabled|band|channel|htmode|encryption' || true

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

echo "=== SWITCH VLAN 9 (5-PORT DUMB AP: 0 1 2 3 4 6t) ==="
swconfig dev switch0 show 2>/dev/null | grep -E 'link: port:|VLAN [89]:|ports:|fid:' || true

echo "=== DUMB AP IPv4 / IPv6 & CONNECTIVITY ==="
ip -br addr show dev br-lan 2>/dev/null || true
ip -6 route show default 2>/dev/null || true
ping -c 2 -W 2 1.1.1.1 || true

echo "=== TBF QoS & mDNS ==="
ls -l /sbin/tc /usr/sbin/wifi-qos-tbf /usr/sbin/umdns 2>/dev/null || true
find /lib/modules -name 'ifb.ko' -o -name 'sch_tbf.ko' -o -name 'sch_ingress.ko' -o -name 'act_mirred.ko' -o -name 'cls_u32.ko' 2>/dev/null || true
ps | grep -E 'dropbear|umdns|dnsmasq|odhcpd|uhttpd|rpcd|pppd' | grep -v grep || true

echo "=== STORAGE & TRIMMED BINARIES ==="
df -h / /overlay /tmp
for bin in fw4 nft dnsmasq odhcpd apk uhttpd rpcd pppd; do
  which "$bin" 2>/dev/null && echo "PRESENT=$bin" || echo "ABSENT=$bin"
done
REMOTE
