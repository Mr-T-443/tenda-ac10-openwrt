#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Build monolithic single-segment cs6c tftp-factory.bin for Tenda AC10 (RTL8197F-VG).

Realtek boot release v554 on Tenda AC10 (RTL8197F-VG) accepts a single-segment
cs6c image burned to 0x00030000 and loaded to 0x80A00000 on boot:
    [0x000000..0x000010] cs6c header (sig='cs6c', start=0x80A00000, burn=0x30000, len=payload_len)
    [0x000010..0x23FFFE] kernel payload (lzma-loader + LZMA kernel+dtb) + 0xFF padding
    [0x23FFFE..0x240000] 2-byte big-endian cs6c checksum fixup word
    [0x240000..end]      SquashFS rootfs (lands byte-exact at flash 0x270000)

Invariants enforced:
  - Total payload length <= 0x5D0000 - 16 so RAM load [0x80A00000..0x80FD0000]
    never overlaps lzma-loader LZMA_TEXT_START_MAIN (0x81000000).
  - Total image length <= 0x5D0000 so flash write never touches rootfs_data (0x600000).
  - sum16(payload) == 0x0000 so bootloader accepts TFTP upload and boots cleanly.
"""
import struct
import sys

KERNEL_PART = 0x240000          # flash 0x030000..0x270000
ROOTFS_MAX = 0x390000           # flash 0x270000..0x600000
SIGNATURE = b"cs6c"
LOAD_ADDR = 0x80A00000
BURN_ADDR = 0x00030000
LZMA_TEXT_START = 0x81000000


def sum16(data: bytes) -> int:
    total = sum(struct.unpack(f">{len(data) // 2}H", data)) & 0xFFFF
    return total


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit("usage: ac10-tftp-image.py <full.bin> <out>")
    full = open(sys.argv[1], "rb").read()
    sig, load, burn, klen = struct.unpack(">4sIII", full[:16])
    if sig != SIGNATURE or load != LOAD_ADDR or burn != BURN_ADDR:
        sys.exit(f"bad full.bin header: sig={sig!r} load={load:#x} burn={burn:#x}")
    if 16 + klen > KERNEL_PART - 2:
        sys.exit(f"kernel payload too large for 2-byte checksum slot: {16 + klen:#x}")

    root = full[KERNEL_PART:]
    if root[:4] not in (b"hsqs", b"sqsh"):
        sys.exit(f"bad rootfs magic at 0x240000: {root[:4]!r}")
    if len(root) % 2:
        root += b"\x00"
    if len(root) > ROOTFS_MAX:
        sys.exit(f"rootfs {len(root)} exceeds {ROOTFS_MAX}")

    # Build payload: kernel_payload | 0xFF pad to 0x23FFFE | 0x0000 chksum slot | rootfs
    k_payload = full[16:16 + klen]
    pad_len = (KERNEL_PART - 16 - 2) - len(k_payload)
    payload = bytearray(k_payload + b"\xff" * pad_len + b"\x00\x00" + root)
    assert len(payload) % 2 == 0
    assert 16 + len(payload) - len(root) == KERNEL_PART
    if LOAD_ADDR + len(payload) >= LZMA_TEXT_START:
        sys.exit(
            f"RAM overlap: {LOAD_ADDR + len(payload):#x} >= LZMA_TEXT_START {LZMA_TEXT_START:#x}"
        )

    fix = (-sum16(bytes(payload))) & 0xFFFF
    struct.pack_into(">H", payload, KERNEL_PART - 16 - 2, fix)

    assert sum16(bytes(payload)) == 0, "final cs6c sum16 != 0"
    hdr = struct.pack(">4sIII", SIGNATURE, LOAD_ADDR, BURN_ADDR, len(payload))
    out = hdr + bytes(payload)
    assert out[KERNEL_PART:KERNEL_PART + 4] in (b"hsqs", b"sqsh")

    open(sys.argv[2], "wb").write(out)
    print(
        f"ac10-tftp: single-segment cs6c total={len(out)} bytes "
        f"(kernel={klen}, rootfs={len(root)} @flash 0x270000, "
        f"ram_end={LOAD_ADDR + len(payload):#x}, fix={fix:#06x})"
    )


if __name__ == "__main__":
    main()
