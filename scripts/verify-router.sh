#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Live post-boot verification script for Tenda AC10 running OpenWrt 6.18
set -euo pipefail

ROUTER="${1:-root@192.168.1.1}"

ssh -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$ROUTER" 'sh -s' <<'REMOTE'
echo "=== UPTIME, KERNEL & MEMORY ==="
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
for n in br-lan eth0 eth0.9 eth0.8 wlan0 wlan1; do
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

echo "=== SWITCH VLAN 9 (LAN) & VLAN 8 (WAN) ==="
swconfig dev switch0 show 2>/dev/null | grep -E 'link: port:|VLAN [89]:|ports:|fid:' || true

echo "=== WAN, IPv4/IPv6 & DNS ==="
ip -4 addr show dev eth0.8 2>/dev/null | grep inet || echo "NO IPv4 ON eth0.8"
ip -6 route show default 2>/dev/null || true
nslookup openwrt.org 127.0.0.1 2>&1 | head -n 8 || true
ping -c 2 -W 2 1.1.1.1 || true

echo "=== STORAGE, LISTENERS & TRIMMED DAEMONS ==="
df -h / /overlay /tmp
netstat -ltn 2>/dev/null | grep -E ':22 |:53 |:80 ' || true
for bin in apk uhttpd rpcd pppd; do
  which "$bin" 2>/dev/null && echo "PRESENT=$bin" || echo "ABSENT=$bin"
done
REMOTE
