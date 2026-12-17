# SPDX-License-Identifier: GPL-2.0-only
# Pinned known-good baseline revisions verified on Tenda AC10 (RTL8197F-VG, 8 MB BH25Q64).
# Automated monthly CI builds fetch the latest upstream OpenWrt main (Linux 6.18) snapshot
# and matching feeds while validating full compatibility before publishing a release.

OPENWRT_URL="https://github.com/openwrt/openwrt.git"
OPENWRT_BRANCH="main"
OPENWRT_COMMIT="82e2e4f492d58b5b6afaf5b55d8286c58da9c224"

FEED_PACKAGES_URL="https://git.openwrt.org/feed/packages.git"
FEED_PACKAGES_BRANCH="master"
FEED_PACKAGES_COMMIT="712ee13a837449fd91b5279048303d3a790d691b"

FEED_LUCI_URL="https://git.openwrt.org/project/luci.git"
FEED_LUCI_BRANCH="master"
FEED_LUCI_COMMIT="4c0a4eda5ea17f9e81fc860366d7d04ce3c21b8e"

TS7022_BASE_URL="https://github.com/rastral-null/openwrt-ts7022.git"
TS7022_BASE_COMMIT="ac3debffc148f6e986d90aa6bb17bd9c53ac6fe9"
