# 02 — Build Environment Setup (From Scratch)

This guide sets up a clean Linux host capable of reproducing the exact Tenda AC10 OpenWrt `6.18.41` firmware from scratch.

---

## 1. Host Requirements

| Resource | Minimum | Verified Build Host (`minipc`) |
|---|---|---|
| **OS** | Ubuntu 22.04 / 24.04 / 26.x or Debian 12+ (`x86_64`) | Ubuntu 26.10 (`x86_64`, Linux `7.3.0`) |
| **CPU** | 4 threads | Intel Core i5-6600T (4c/4t @ 2.70 GHz) |
| **RAM** | 8 GB | 16 GB |
| **Free Disk Space** | 25 GB (build tree + toolchain + `dl/` + `.ccache`) | 280 GB free SSD |
| **User Account** | Non-root user | `shuhaib` |

### Verified Host Toolchain Versions
- `gcc`: `15.3.0` (`gcc (Ubuntu 15.3.0-4ubuntu1) 15.3.0`)
- `GNU Make`: `4.4.1`
- `Python`: `3.14.8`
- `git`: `2.55.0`
- `ccache`: `4.13.6`
- `gh`: `2.46.0` (optional, for GitHub publishing)

---

## 2. Install Host Dependencies (Ubuntu / Debian)

```bash
sudo apt-get update
sudo apt-get install -y \
  build-essential clang flex bison g++ gawk \
  gcc-multilib g++-multilib gettext git libncurses-dev libssl-dev \
  python3 python3-distutils-extra python3-setuptools \
  rsync swig unzip zlib1g-dev file wget curl ccache \
  squashfs-tools lzma-alone zstd xz-utils \
  openssh-client picocom busybox
```

> **Note on Ubuntu 24.04+ / 26.x:** `python3-distutils` was removed in Python 3.12+; `python3-setuptools` replaces it. If `python3-distutils-extra` is unavailable on a future release, omit it — OpenWrt builds cleanly with `python3` and `python3-setuptools`.
>
> **Note on `squashfs-tools` and `picocom`/`busybox`:** `unsquashfs` is used for pre-flash rootfs verification; `picocom` and `busybox tftp` are used for UART serial console access and TFTP recovery.

---

## 3. Optional: UART Serial & LAN Network Access Setup

If this machine is also connected to the Tenda AC10 for flashing and debugging:

### Serial Port Permissions (USB-to-TTL 3.3V UART)
```bash
sudo usermod -aG dialout "$USER"
# Log out and back in for group membership to take effect
```
Connect USB-UART to the AC10 UART header (`TX`, `RX`, `GND` — **do not connect VCC**), then verify `/dev/ttyUSB0` appears and connect at `115200 8N1`:
```bash
picocom -b 115200 /dev/ttyUSB0
```

### Dedicated LAN Ethernet Interface
Assign a static IP in `192.168.1.0/24` (e.g., `192.168.1.2/24`) on the NIC wired to one of the AC10 LAN ports:
```bash
# Example (replace eth_lan with your interface name, e.g., enx1c860b363c3c)
sudo ip addr replace 192.168.1.2/24 dev eth_lan
sudo ip link set eth_lan up
```
This same `192.168.1.2/24` address works for both:
- OpenWrt SSH/LuCI (`192.168.1.1`)
- Realtek bootloader TFTP recovery (`192.168.1.6`)

---

## 4. Recommended Shared Cache Layout

To avoid re-downloading hundreds of megabytes of OpenWrt tarballs or recompiling GCC/musl/Linux across clean rebuilds, keep shared `dl/` and `.ccache/` directories outside `build-ac10/`:

```bash
mkdir -p "$HOME/openwrt/dl" "$HOME/openwrt/.ccache"
```

Pass them to `scripts/build-ac10.sh`:
```bash
SHARED_DL="$HOME/openwrt/dl" SHARED_CCACHE="$HOME/openwrt/.ccache" ./scripts/build-ac10.sh
```

`ac10_vg.diffconfig` already enables `CONFIG_CCACHE=y`, so subsequent rebuilds complete in a fraction of the initial build time.

---

## 5. Critical Host Rules

1. **Never build as `root`.** OpenWrt's buildroot refuses to run under UID 0 unless overridden, and root-owned build files break permissions.
2. **Avoid spaces in build paths.** Keep the checkout path simple (e.g., `/home/<user>/tenda-ac10-openwrt`).
3. **Preserve file permissions in Git.** Ensure `core.filemode` is not stripped on `overlay/package/base-files/files/lib/upgrade/do_stage2` (`0755`); `scripts/build-ac10.sh` explicitly runs `chmod 755` as an extra safeguard.
