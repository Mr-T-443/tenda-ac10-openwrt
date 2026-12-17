# 04 — Automated Cloud Builds (GitHub Actions) & Local Reproducible Builds

All resource-intensive firmware compilation runs automatically on **GitHub Actions** (`.github/workflows/build-firmware.yml`). Local builds are also supported via the same canonical scripts.

---

## 1. Automated Monthly & Manual GitHub Actions Builds (Recommended)

### Scheduled Monthly Builds
- **Schedule:** Runs automatically on the **first Monday of every month** at `04:00 UTC` (`cron: '0 4 1-7 * *'` gated by `dow == 1 && dom <= 7`).
- **Source Mode:** Fetches the latest upstream OpenWrt `main` (Linux `6.18`) snapshot and matching `packages` + `luci` feeds.
- **Safety Gates Before Publishing:**
  1. Verifies upstream OpenWrt still provides `target/linux/generic/kernel-6.18`.
  2. Runs `scripts/apply-upstream-patches.py` (fails loudly if any required hook is missing).
  3. Tests `feeds-patches/luci-mod-network/100-rx23302-wireless-rtl8192cd.patch` early (`make package/feeds/luci/luci-mod-network/prepare`).
  4. Runs `make target/linux/prepare V=s` and `{ yes '' || true; } | make kernel_oldconfig V=s` to verify kernel `6.18` patches and sync any new Kconfig symbols cleanly.
  5. Compiles full firmware and runs `scripts/ac10-verify-artifacts.sh`:
     - Hard partition bounds (`mtd1 <= 2,304 KiB`, `mtd2 <= 3,648 KiB`, `full.bin <= 5,952 KiB`)
     - `cs6c` header (`0x80A00000` / `0x00030000`), `sum16 == 0`, `tftp-factory.bin` `ram_end < 0x81000000`
     - `fwtool` metadata (`tenda,ac10-vg`)
     - All 18 decompiled DTB hardware checks
     - SquashFS audit (required binaries, kernel modules, minified LuCI `rtl8192cd` patch, `do_stage2` mode `0755`, `sh -n` syntax validation on all 16 custom scripts, JSON validation on `openwrt-services.json`, and top-20 largest files report)
  6. Publishes a GitHub Release **only if every check passes 100%** and refuses to overwrite any existing release tag so previous releases remain permanently available for rollback.

### Manual Trigger (`workflow_dispatch`)
Trigger from the GitHub UI (**Actions -> Build & Release Tenda AC10 OpenWrt Firmware -> Run workflow**) or via GitHub CLI:
```bash
# Latest upstream OpenWrt main snapshot + publish release
gh workflow run build-firmware.yml -R Mr-T-443/tenda-ac10-openwrt -f source_mode=latest -f publish_release=true

# Known-good pinned baseline from versions.sh (dry-run without publishing release)
gh workflow run build-firmware.yml -R Mr-T-443/tenda-ac10-openwrt -f source_mode=pinned -f publish_release=false
```

---

## 2. Local Reproducible Build (Optional)

After installing host prerequisites ([`docs/02-build-environment.md`](02-build-environment.md)):

```bash
git clone https://github.com/Mr-T-443/tenda-ac10-openwrt.git
cd tenda-ac10-openwrt

# Pinned known-good baseline (versions.sh):
./scripts/ac10-assemble-build.sh

# Or latest upstream OpenWrt main snapshot:
OPENWRT_REF=latest OPENWRT_MIRROR_FEEDS=1 ./scripts/ac10-assemble-build.sh
```

`scripts/ac10-assemble-build.sh` automatically invokes `scripts/ac10-verify-artifacts.sh ./openwrt` at the end of every build.

---

## 3. Published Release Artifacts

Every verified GitHub Release includes:
- `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-sysupgrade.bin` — For LuCI Web UI and `ac10-sysupgrade` / SSH upgrades.
- `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-tftp-factory.bin` — For `<RealTek>` TFTP first-time install & unbrick (`192.168.1.6`).
- `openwrt-rtl819x-rtl8197f-tenda_ac10_vg-squashfs-full.bin`, `-kernel.bin`, `-rootfs.bin` — Raw flashable partition images.
- `SHA256SUMS` — Cryptographic checksums for all artifacts.
- `openwrt-rtl819x-rtl8197f-tenda_ac10_vg.manifest` — Complete package list with exact versions.
- `profiles.json`, `version.buildinfo`, `feeds.buildinfo`, `ac10-release.txt` — Upstream OpenWrt commit/version metadata.
- `verify-report.log`, `build-tail.log` — Automated pre-flash audit output and build log tail.
