# 04 — Step-by-Step Reproducible Firmware Build

Follow this guide to rebuild the exact Tenda AC10 OpenWrt `6.18.41` images on a fresh machine.

---

## 1. Automated One-Command Build (Recommended)

After installing host dependencies ([`docs/02-build-environment.md`](02-build-environment.md)):

```bash
git clone git@github.com:Mr-T-443/tenda-ac10-openwrt.git
cd tenda-ac10-openwrt

# Optional: reuse shared dl/ and .ccache/ directories
SHARED_DL="$HOME/openwrt/dl" \
SHARED_CCACHE="$HOME/openwrt/.ccache" \
./scripts/ac10-assemble-build.sh

# Run full automated pre-flash verification
./scripts/ac10-verify-artifacts.sh ./openwrt
```

What `scripts/ac10-assemble-build.sh` (or `scripts/build-ac10.sh`) performs automatically:
1. Clones `rastral-null/openwrt-ts7022` at pinned commit `04eda80`.
2. Clones `openwrt/openwrt` at pinned commit `82e2e4f492d58b5b6afaf5b55d8286c58da9c224`.
3. Applies `patches/openwrt-upstream.patch` cleanly (dry-run checked first).
4. Copies the `openwrt-ts7022` base overlay, then applies this repository's `overlay/` on top and enforces `chmod 755` on `do_stage2`, `stage2`, `ac10-full-image.py`, and `ac10-tftp-image.py`.
5. Validates all AC10 source invariants (DTS, Flash ID, MAC parsers, pinmux, `RAMFS_COPY_*`).
6. Configures pinned `packages` and `luci` feeds, runs `feeds update -a` and `feeds install -a`.
7. Copies `target/linux/rtl819x/ac10_vg.diffconfig` -> `.config`, runs `make defconfig`, and verifies `DEFCONFIG_INVARIANTS_OK`.
8. Downloads tarballs and compiles (`make -j$(($(nproc)+1))`).

---

## 2. Manual Step-by-Step Build (Full Transparency)

If you want to run or debug every step manually:

```bash
source ./versions.sh

# 1. Fetch pinned repos
git clone "$TS7022_BASE_URL" openwrt-ts7022
git -C openwrt-ts7022 checkout "$TS7022_BASE_COMMIT"

git clone "$OPENWRT_URL" build-ac10
cd build-ac10
git checkout "$OPENWRT_COMMIT"

# 2. Apply base + AC10 overlays + upstream patch
cp -a ../openwrt-ts7022/openwrt/. .
cp -a ../overlay/. .
chmod 755 package/base-files/files/lib/upgrade/do_stage2 \
          package/base-files/files/lib/upgrade/stage2 \
          scripts/ac10-full-image.py \
          scripts/ac10-tftp-image.py
git apply ../patches/openwrt-upstream.patch

# 3. Pin and install feeds
cat > feeds.conf <<EOF
src-git packages $FEED_PACKAGES_URL^$FEED_PACKAGES_COMMIT
src-git luci $FEED_LUCI_URL^$FEED_LUCI_COMMIT
EOF
./scripts/feeds update -a
./scripts/feeds install -a

# 4. Configure target
cp target/linux/rtl819x/ac10_vg.diffconfig .config
make defconfig

# 5. Download & build
make -j"$(($(nproc)+1))" download
make -j"$(($(nproc)+1))"
```

If a build fails, re-run single-threaded with verbose output to see the exact compiler error:
```bash
make -j1 V=sc
```

---

## 3. Fast Incremental Rebuilds

After the initial full build (which builds toolchain + kernel + all packages), small changes take 30–90 seconds:

### After Editing `base-files` Scripts (`do_stage2`, `platform.sh`, `uci-defaults`, `02_network`, Wi-Fi scripts)
```bash
cd build-ac10
make -j5 package/base-files/{compile,install}
make -j5 target/linux/install
```

### After Editing DTS (`rtl8197f_tenda_ac10_vg.dts`) or Kernel Patches
```bash
cd build-ac10
make -j5 target/linux/{compile,install}
```

> **Note:** `scripts/build-ac10.sh` runs `git reset --hard && git clean -fdq` at the start of a full run. If you edit files directly inside `build-ac10/`, copy them back into `overlay/` before running `scripts/build-ac10.sh`.

---

## 4. Output Artifacts & Verified Checksums (Dumb AP + 5-Port Switch + TBF QoS)

Output directory: `openwrt/bin/targets/rtl819x/rtl8197f/`

| Artifact | Size (Bytes) | Verified SHA-256 (`2026-12-08` `ap_tenda` Dumb AP Build) | Purpose |
|---|---:|---|---|
| `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin` | `4,440,333` | `496822b6df8fddc0d3fc88cde0122065a5b409de214ab3f119e5644e326cf6a9` | Routine SSH upgrade (`full.bin` + `fwtool` metadata) |
| `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin` | `4,440,066` | `f4d75e314821d0770ef966ada127e5519a0f995758db1f371b5e958a101865d4` | First-time install / TFTP recovery at `192.168.1.6` (single-segment `cs6c`, `ram_end=0x80e3bff2`) |
| `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-full.bin` | `4,440,066` | `84c3062909a83740c37d2b9adfa63e00cc80b53bdb4391afa1992037f92dfac1` | Raw combined `kernel` (`0x240000`) + `rootfs` starting at flash `0x30000` |
| `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-kernel.bin` | `1,979,426` | `b01b0f7e291e9156fa026169b6c529b16e6df65122485b5bd85585bcafc5e215` | Standalone `cs6c` kernel + DTB for `mtd1` (`370 KiB` free in `kernel` partition) |
| `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-rootfs.bin` | `2,080,770` | `e335e982f5a53135acec0827f1934df98a2be0246dc80ada8ebe07915c62435a` | Checksummed SquashFS for `mtd2` (`1,615 KiB` free in `rootfs` partition) |
| `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-initramfs-kernel.bin` | — | See [`reference/sha256sums.txt`](../reference/sha256sums.txt) | RAM-bootable initramfs image (`LZMA_TEXT_START=0x82000000`) |

> **Comparison vs. Earlier Builds:** `rootfs.bin` shrunk from `3,616,770` B (`116 KiB` free, 113-pkg LuCI build) -> `2,560,002` B (`1,147 KiB` free, 67-pkg Tier 2 router) -> **`2,080,770` B (`1,615 KiB` free, 52-pkg Dumb AP + TBF QoS)**, saving **`1,536,000` B (`1,500` KiB)** overall.

---

## 5. Pre-Flash Image Verification Checklist

Run the automated verifier (checks artifact sizes, partition bounds, `cs6c` headers, `sum16 == 0`, `fwtool` metadata, 18 decompiled DTB invariants, SquashFS `0755` `do_stage2`, AC10 scripts, and Tier 1/2 trims):

```bash
./scripts/ac10-verify-artifacts.sh ./openwrt
```

Or inspect manually:

```bash
cd build-ac10
OUT="bin/targets/rtl819x/rtl8197f"

# 1. Verify do_stage2 is executable (0755) and AC10 scripts are inside rootfs
unsquashfs -ll "$OUT/openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-rootfs.bin" \
  | grep -E 'do_stage2|stage2|06_switch_vlan_ids|99-rx23302-leds|rtl8192cd.sh|02_network'

# 2. Verify AC10 DTB contains LEDs and reset button
strings build_dir/target-mipsel_24kc_musl/linux-rtl819x_rtl8197f/image-rtl8197f_tenda_ac10_vg.dtb \
  | grep -E 'Tenda AC10|blue:sys|blue:wifi|gpio-keys-polled'

# 3. Verify cs6c header, burn/load addresses, SquashFS magic at 0x240000, and sum16 == 0
python3 - <<'PY'
import struct
for name in ("sysupgrade", "tftp-factory"):
    p = f"bin/targets/rtl819x/rtl8197f/openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-{name}.bin"
    d = open(p, "rb").read()
    sig, start, burn, length = struct.unpack(">4sIII", d[:16])
    sq = d[0x240000:0x240004]
    payload = d[16:16+length]
    s16 = sum(struct.unpack(f">{len(payload)//2}H", payload)) & 0xFFFF
    print(f"{name:13s} size={len(d)} sig={sig} start={start:#x} burn={burn:#x} sq@0x240000={sq} sum16={s16:#06x}")
    assert sig == b"cs6c" and start == 0x80A00000 and burn == 0x30000
    assert sq in (b"hsqs", b"sqsh") and s16 == 0
print("ALL_CHECKS_PASSED")
PY
```

Expected: `-rwxr-xr-x` on `do_stage2`, all DTB nodes present, and `ALL_CHECKS_PASSED`.
