#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Build full.bin for Tenda AC10 (RTL8197F-VG, 8MB BH25Q64) starting at flash 0x30000:
    kernel (cvimg cs6c @0x80A00000) | 0xFF pad to 0x240000 | rootfs (squashfs + rtl819x chksum)
Flash layout:
    0x000000..0x030000  boot + cfg (read-only)
    0x030000..0x270000  kernel (0x240000)
    0x270000..0x600000  rootfs (0x390000)
    0x600000..0x800000  rootfs_data (0x200000)
"""
import os
import struct
import subprocess
import sys

KERNEL_MAX = 0x240000
ROOTFS_MAX = 0x390000
SIGNATURE = b"cs6c"
LOAD_ADDR = 0x80A00000
BURN_ADDR = 0x00030000


def sum16(data: bytes) -> int:
    s = 0
    for i in range(0, len(data) - 1, 2):
        s = (s + ((data[i] << 8) | data[i + 1])) & 0xFFFF
    if len(data) % 2:
        s = (s + (data[-1] << 8)) & 0xFFFF
    return s


def main() -> None:
    if len(sys.argv) != 4:
        sys.exit("usage: ac10-full-image.py <kernel.bin> <rootfs.squashfs> <out>")
    kern_p, root_p, out_p = sys.argv[1:]

    kern = open(kern_p, "rb").read()
    if len(kern) < 16:
        sys.exit("kernel too short for cs6c header")
    sig, load, burn, klen = struct.unpack(">4sIII", kern[:16])
    if sig != SIGNATURE or load != LOAD_ADDR or burn != BURN_ADDR:
        sys.exit(f"bad cs6c kernel header: sig={sig!r} load={load:#x} burn={burn:#x}")
    if 16 + klen > len(kern):
        sys.exit(f"kernel header len {klen:#x} exceeds file {len(kern):#x}")
    if len(kern) > KERNEL_MAX:
        sys.exit(f"kernel {len(kern)} exceeds partition {KERNEL_MAX}")
    if sum16(kern[16:16 + klen]) != 0:
        sys.exit("kernel cs6c checksum != 0")

    tmp = out_p + ".rootfs"
    with open(root_p, "rb") as f, open(tmp, "wb") as g:
        g.write(f.read())
    chk = os.path.join(os.path.dirname(os.path.abspath(__file__)), "rtl819x-rootfs-chksum.py")
    subprocess.run([sys.executable, chk, tmp], check=True)
    root = open(tmp, "rb").read()
    os.unlink(tmp)

    if root[:4] not in (b"hsqs", b"sqsh"):
        sys.exit("rootfs is not squashfs")
    if len(root) > ROOTFS_MAX:
        sys.exit(f"rootfs {len(root)} exceeds partition {ROOTFS_MAX}")
    if sum16(root) != 0:
        sys.exit("rootfs checksum != 0")

    img = kern + b"\xff" * (KERNEL_MAX - len(kern)) + root
    open(out_p, "wb").write(img)
    print(
        f"ac10-full: kernel={len(kern)} (free {KERNEL_MAX - len(kern)}), "
        f"rootfs={len(root)} (free {ROOTFS_MAX - len(root)}), total={len(img)} bytes"
    )


if __name__ == "__main__":
    main()
