#!/usr/bin/env python3
"""Patch vladisslav2011 OpenWrt AC10U image for Tenda AC10 (RTL8197F-VG + BH25Q64):
1. Change cs6c RAM load/start address from 0x80500000 -> 0x80a00000
   (loader at 0x10 is already self-relocating and copies only 0x1e1b00 bytes down to 0x80500000).
2. Patch kernel spi_nor_ids / flash_info tables so Bohong BH25Q64 (JEDEC 0x684017, 8MB, 64KB erase)
   is natively recognized by m25p80.
3. Recompress kernel with exact OpenWrt LZMA1 settings (lc=1, lp=2, pb=2, dict=8MB),
   relocate the 8-byte loader argv table by +0x1000 (0x161af0 -> 0x162af0),
   and update the 3 loader immediate offsets (0x805001ac, 0x8050032c, 0x8050033c).
4. Recompute 16-bit Realtek cs6c checksum so sum16(payload) == 0x0000.
"""
import struct
import lzma

SRC = "/home/shuhaib/Downloads/openwrt-rtkmipsel-rtl8197f-ac10u-squashfs-sysupgrade.bin"
OUT = "/home/shuhaib/tenda-ac10-work/openwrt_ac10_bh25q64_80a00000.bin"

d = bytearray(open(SRC, "rb").read())

sig, start, burn, length = struct.unpack(">4sIII", d[:16])
assert sig == b"cs6c" and start == 0x80500000 and burn == 0x30000 and length == 0x70fff0

# 1. Decompress original LZMA kernel at 0x17f0
decomp = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE)
dec = bytearray(decomp.decompress(bytes(d[0x17f0:0x1f0000])))
orig_comp_len = (0x1f0000 - 0x17f0) - len(decomp.unused_data)
assert orig_comp_len == 0x1602e1

# 2. Patch BOTH SPI flash tables for BH25Q64 (0x684017, 8MB, 64KB 0xd8 erase, flags=0)
assert struct.unpack("<I", dec[0x3f29c0:0x3f29c4])[0] == 0xc84017  # gd25q64 in Table B
assert struct.unpack("<I", dec[0x3f29d0:0x3f29d4])[0] == 0x10000
assert struct.unpack("<I", dec[0x3f1ae8:0x3f1aec])[0] == 0xef3017  # w25x64 in Table A
assert struct.unpack("<I", dec[0x3f1af8:0x3f1afc])[0] == 0x10000

struct.pack_into("<I", dec, 0x3f29c0, 0x684017)
struct.pack_into("<I", dec, 0x3f29d0, 0x0)
struct.pack_into("<I", dec, 0x3f1ae8, 0x684017)
struct.pack_into("<I", dec, 0x3f1af8, 0x0)

# 3. Recompress with exact LZMA1 settings (lc=1, lp=2, pb=2, dict=8MB)
filters = [{
    "id": lzma.FILTER_LZMA1,
    "preset": 9 | lzma.PRESET_EXTREME,
    "lc": 1,
    "lp": 2,
    "pb": 2,
    "dict_size": 0x800000,
}]
comp = lzma.compress(bytes(dec), format=lzma.FORMAT_ALONE, filters=filters)
# Set exact uncompressed size in 13-byte LZMA_ALONE header
comp = comp[:5] + struct.pack("<Q", len(dec)) + comp[13:]

# Verify round-trip decompression
assert lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(comp) == bytes(dec)

new_lzma_end_off = 0x17f0 + len(comp)
new_lzma_end_va = 0x80500000 + new_lzma_end_off - 0x10
assert new_lzma_end_va < 0x80662ae0, f"LZMA stream overflowed into 0x80662ae0: {hex(new_lzma_end_va)}"
assert (new_lzma_end_va >> 16) == 0x8066, f"Unexpected upper 16 bits: {hex(new_lzma_end_va)}"
new_lzma_end_lo = new_lzma_end_va & 0xFFFF
assert new_lzma_end_lo < 0x8000, "Signed addiu overflow"

# 4. Patch cs6c start address -> 0x80a00000
struct.pack_into(">I", d, 4, 0x80a00000)

# 5. Relocate 8-byte argv table from 0x161af0 (VA 0x80661ae0) -> 0x162af0 (VA 0x80662ae0)
argv_bytes = bytes(d[0x161af0:0x161af8])
assert argv_bytes == bytes.fromhex("8c17508088175080"), f"Unexpected argv bytes: {argv_bytes.hex()}"
assert all(b == 0 for b in d[0x161af8:0x163000]), "Destination area not zero!"

# Clear old LZMA + old argv area, write new LZMA + relocated argv
d[0x17f0:0x162af0] = b"\x00" * (0x162af0 - 0x17f0)
d[0x17f0:0x17f0 + len(comp)] = comp
d[0x162af0:0x162af8] = argv_bytes

# 6. Patch the 3 loader instructions referencing 0x1ac1 and 0x1ae0
# File offset = 0x10 + (VA - 0x80500000)
off_end = 0x10 + 0x1ac
off_lw  = 0x10 + 0x32c
off_add = 0x10 + 0x33c
assert struct.unpack("<I", d[off_end:off_end+4])[0] == 0x24421ac1
assert struct.unpack("<I", d[off_lw:off_lw+4])[0]   == 0x8e461ae0
assert struct.unpack("<I", d[off_add:off_add+4])[0] == 0x26451ae0

struct.pack_into("<I", d, off_end, 0x24420000 | new_lzma_end_lo)
struct.pack_into("<I", d, off_lw,  0x8e462ae0)
struct.pack_into("<I", d, off_add, 0x26452ae0)

# 7. Recompute 16-bit Realtek checksum at 0x1e1b00 (original checksum slot before SquashFS)
# Zero the 2-byte checksum slot at 0x1e1b00 first
d[0x1e1b00:0x1e1b02] = b"\x00\x00"
payload = d[16:16+length]
total = sum(struct.unpack(f">{len(payload)//2}H", payload)) & 0xFFFF
fix = (-total) & 0xFFFF
struct.pack_into(">H", d, 0x1e1b00, fix)

# Final verification
payload_check = d[16:16+length]
sum16 = sum(struct.unpack(f">{len(payload_check)//2}H", payload_check)) & 0xFFFF
assert sum16 == 0, f"Final checksum failed: {hex(sum16)}"
assert d[0x1f0000:0x1f0004] == b"hsqs", "SquashFS magic moved!"

open(OUT, "wb").write(d)
print(f"BUILT: {OUT}")
print(f"  Size:          {len(d)} bytes ({hex(len(d))})")
print(f"  cs6c header:   start=0x80a00000 burn=0x00030000 len={hex(length)}")
print(f"  LZMA stream:   0x17f0 .. {hex(new_lzma_end_off)} (VA end {hex(new_lzma_end_va)}, len={len(comp)})")
print(f"  argv table:    0x162af0 (VA 0x80662ae0)")
print(f"  SquashFS:      0x1f0000 (magic={d[0x1f0000:0x1f0004]})")
print(f"  cs6c sum16:    {hex(sum16)} (fix word @0x1e1b00 = {hex(fix)})")
