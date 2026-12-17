# SPDX-License-Identifier: GPL-2.0-only
# Pinned known-good baseline revisions verified in CI on Tenda AC10 (RTL8197F-VG, 8 MB BH25Q64).
# Automated monthly CI builds fetch the latest upstream OpenWrt main (Linux 6.18) snapshot
# and matching feeds while validating full compatibility before publishing a release.

OPENWRT_URL="https://github.com/openwrt/openwrt.git"
OPENWRT_BRANCH="main"
OPENWRT_COMMIT="c943fbc8b7ceb5f01c05da382a099eb99f75f883"

FEED_PACKAGES_URL="https://git.openwrt.org/feed/packages.git"
FEED_PACKAGES_BRANCH="master"
FEED_PACKAGES_COMMIT="e25cf0dccfcb25656b72f7f4e69868ee5e84da3c"

FEED_LUCI_URL="https://git.openwrt.org/project/luci.git"
FEED_LUCI_BRANCH="master"
FEED_LUCI_COMMIT="00ed8fab65c7da9ed720dbdf524ddca5b6d310fe"

TS7022_BASE_URL="https://github.com/rastral-null/openwrt-ts7022.git"
TS7022_BASE_COMMIT="ac3debffc148f6e986d90aa6bb17bd9c53ac6fe9"
