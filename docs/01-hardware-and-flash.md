# 01 — Hardware Specifications, Pinout, Flash Map & Bootloader

This document records the hardware-verified specifications of the **Tenda AC10 (RTL8197F-VG)** variant (`board_name = tenda,ac10-vg`).

> **Important Variant Note:** Tenda sold multiple AC10 hardware revisions (v1/v2/v3/v4) with different SoCs, RAM sizes, and SPI-NOR chips. This port targets the **RTL8197F-VG + 128 MB DDR2 + 8 MB Bohong/Boya `BH25Q64` + `RTL8367RB-VB` + `RTL8812FE`** revision. Always verify your serial boot log and flash JEDEC ID before flashing.

---

## 1. Core Hardware Specifications

| Component | Specification | Verification Source |
|---|---|---|
| **SoC** | Realtek `RTL8197F-VG` | Bootlog, `BOOTSTRAP = 81970001 0 41258ee0 80003000` |
| **CPU** | MIPS 24Kc V8.5 (`mipsel_24kc`, little-endian, MIPS32r2 + MIPS16, 1 core, `663.55 BogoMIPS`) | `/proc/cpuinfo` |
| **RAM** | 128 MB DDR2 (`0x00000000–0x07ffffff`, `121,776 KiB` usable by Linux) | DTS `memory`, `dmesg` |
| **SPI-NOR Flash** | 8 MB Bohong `BH25Q64` / Boya `BY25Q64` (JEDEC ID `0x684017`, uniform 4 KB/64 KB erase) | `spi-nor`, `487-bohong-bh25q64-skip-sfdp.patch` |
| **SPI Controller** | Realtek `spi-sheipa` (`spi0.0`, `spi-max-frequency = 15 MHz`, `div 7`, no SFDP `0x5A` support) | `dmesg`, DTS |
| **External Switch** | Realtek `RTL8367RB-VB` (Chip ID `0x6367`, Version `0x0020`, `rtl8367b` driver, `switch0`) | Live `/dev/mem` SMI scan, `dmesg` |
| **SoC Ethernet** | `rtl819x-eth` (`18010000.ethernet`, IRQ 4) connected via RGMII to external switch port `6` (1000baseT full-duplex) | `dmesg`, `swconfig` |
| **2.4 GHz Radio** | SoC-integrated RTL8197F 2x2 802.11n (`wlan0`, `phyBandSelect: 1`) | `RTK-8192FE-wlan-driver 3.8.0` |
| **5 GHz Radio** | Realtek `RTL8812FE` on PCIe0 (`10ec:f812`, 2x2 802.11ac, `wlan1`, `phyBandSelect: 2`) | `dmesg` (`Hardware type = RTL8812FE`) |
| **UART Console** | `ttyS0`, `ns16550a` @ `0x18147000`, IRQ 9, 100 MHz clock, **`115200 8N1`**, 3.3V TTL | `RTL8197FVG.dtsi`, `picocom` |

---

## 2. Verified GPIO Pinout

The RTL8197F exposes two 32-line GPIO banks:
- `gpio0` (`0x18003500`): lines 0–31 (Ports A–D)
- `gpio1` (`0x1800351c`): lines 0–31 (Linux global GPIO 32–63, Ports E–H)

All AC10 peripheral pins live on **`&gpio1`** (`target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts`):

| Function | DTS Specifier | Global GPIO / Port | Polarity | Notes |
|---|---|---|---|---|
| **Wi-Fi LED (`blue:wifi`)** | `<&gpio1 1 GPIO_ACTIVE_LOW>` | GPIO 33 / Port E1 | Active Low | Driven by `netdev` trigger on `wlan0`. Requires pinmux re-assertion (`BSP_PIN_MUX_SEL17 = 0xB8000844`, bit 28) in `/etc/init.d/rx23302-led` because `rtl8192cd` reclaims E1 on probe. |
| **System LED (`blue:sys`)** | `<&gpio1 3 GPIO_ACTIVE_LOW>` | GPIO 35 / Port E3 | Active Low | Aliased to `led-boot`, `led-failsafe`, `led-running`, `led-upgrade`; steady `default-on` after boot. Verified from AC10 bootcode. |
| **Reset Button (`reset`)** | `<&gpio1 4 GPIO_ACTIVE_LOW>` | GPIO 36 / Port E4 | Active Low | `gpio-keys-polled` (`poll-interval = 20 ms`, `debounce-interval = 60 ms`, `KEY_RESTART`). Handled by `gpio_button_hotplug` -> `/etc/rc.button/reset`. |
| **Switch SMI SDA** | `<&gpio1 23 GPIO_ACTIVE_HIGH>` | GPIO 55 / Port G7 | Active High | Verified via live `/dev/mem` SMI bus scan returning chip `0x6367` / ver `0x0020`. |
| **Switch SMI SCK** | `<&gpio1 24 GPIO_ACTIVE_HIGH>` | GPIO 56 / Port H0 | Active High | Bit-banged SMI clock for `RTL8367RB-VB`. |
| **Switch Reset** | `<&gpio1 26 GPIO_ACTIVE_LOW>` | GPIO 58 / Port H2 | Active Low | Hardware reset line to `RTL8367RB-VB`. |

### External Switch CPU Interface (`RTL8367RB-VB`)
```dts
switch0: switch {
	compatible = "realtek,rtl8367b";
	sck-gpios = <&gpio1 24 GPIO_ACTIVE_HIGH>;
	sda-gpios = <&gpio1 23 GPIO_ACTIVE_HIGH>;
	reset-gpios = <&gpio1 26 GPIO_ACTIVE_LOW>;
	realtek,cpu-port = <6>;
	realtek,extif = <6 0 5 1 1 1 1 1 1 2>;
};
```
- `realtek,extif` configures port 6 (EXTIF1) for **1000baseT full-duplex RGMII** with TX/RX flow control and verified `0` FCS / `0` symbol errors.
- Switch port mapping on the Tenda AC10 PCB:
  - **Ports `0, 1, 2, 3`**: LAN ports (VLAN `9`, untagged, PVID `9`, FID `0`)
  - **Port `4`**: WAN port (VLAN `8`, untagged, PVID `8`, FID `1`)
  - **Port `6`**: CPU RGMII link to RTL8197F `eth0` (tagged in both VLAN `8` and VLAN `9`)
  - **Ports `5, 7`**: Unconnected

---

## 3. 8 MB SPI-NOR Flash Layout

Defined in `target/linux/rtl819x/dts/rtl8197f_tenda_ac10_vg.dts` and enforced by `scripts/ac10-full-image.py`, `scripts/ac10-tftp-image.py`, and `lib/upgrade/platform.sh`:

| MTD Device | Label | Offset | Size (Hex) | Size (Human) | Flags | Purpose |
|---|---|---|---|---|---|---|
| `mtd0` | `boot` | `0x000000` | `0x030000` | 192 KiB | `read-only` (`0x800`) | Realtek bootloader (`0x000000–0x01FFFF`) + Tenda factory config/calibration (`0x020000–0x02FFFF`) |
| `mtd1` | `kernel` | `0x030000` | `0x240000` | 2,304 KiB (2.25 MiB) | `rw` (`0xc00`) | `cs6c`-wrapped LZMA loader + Linux `6.18.41` kernel + appended DTB |
| `mtd2` | `rootfs` | `0x270000` | `0x390000` | 3,648 KiB (3.56 MiB) | `rw` (`0xc00`) | SquashFS root filesystem + 2-byte Realtek rootfs checksum trailer |
| `mtd3` | `rootfs_data` | `0x600000` | `0x200000` | 2,048 KiB (2.00 MiB) | `rw` (`0xc00`) | Persistent JFFS2 overlay mounted on `/overlay` |

**Total flash size:** `0x030000 + 0x240000 + 0x390000 + 0x200000 = 0x800000` (8,388,608 bytes = 8 MiB).
**Maximum combined `kernel + rootfs` image size (`IMAGE_SIZE`):** `0x5D0000` = `5,952 KiB` (`6,094,848` bytes).

---

## 4. Factory Calibration & MAC Layout (`mtd0` @ `0x20000`)

Unlike TS-7022 (which uses a binary `H601` header at `boot+0x20000`), Tenda AC10 stores factory identity, Wi-Fi RF calibration (`HW_WLAN0_*`, `HW_WLAN1_*`), and MAC addresses as **null-terminated ASCII `KEY=VALUE` strings** starting at `0x20000` inside `mtd0` (16 KiB window: `bs=4096 skip=32 count=4`).

Key factory entries found in `mtd0@0x20000`:
- `TENDA.lan_mac` — Base Ethernet LAN MAC
- `TENDA.wlan0_mac` — **5 GHz** Wi-Fi MAC (`HW_WLAN0_*` = RTL8812FE in Tenda/Realtek naming)
- `TENDA.wlan1_mac` — **2.4 GHz** Wi-Fi MAC (`HW_WLAN1_*` = SoC 2.4 GHz in Tenda/Realtek naming)
- `HW_WLAN0_*` / `HW_WLAN1_*` — TX power tables, TSSI, thermal calibration, XCAP, regdomain
- `HW_NIC0_ADDR`, `HW_NIC1_ADDR` — Legacy NIC address records

### Verified MAC Allocation on Live Hardware

Because Linux assigns `wlan0` to the 2.4 GHz radio and `wlan1` to the 5 GHz radio (the reverse of Tenda's `HW_WLAN0`/`HW_WLAN1` numbering), our `lib/netifd/wireless/rtl8192cd.sh` inspects `/proc/<ifname>/mib_rf` (`phyBandSelect: 2` = 5 GHz) rather than interface name:

| Linux Interface | Role | Derivation | Verified Unit MAC |
|---|---|---|---|
| `eth0` / `eth0.9` / `br-lan` | LAN | `TENDA.lan_mac` | `50:2b:73:b4:6e:d0` |
| `eth0.8` | WAN | `macaddr_add(TENDA.lan_mac, 4)` | `50:2b:73:b4:6e:d4` |
| `wlan0` | 2.4 GHz Wi-Fi | `TENDA.wlan1_mac` (`phyBandSelect != 2`) | `50:2b:73:b4:6e:d1` |
| `wlan1` | 5 GHz Wi-Fi | `TENDA.wlan0_mac` (`phyBandSelect == 2`) | `50:2b:73:b4:6e:d5` |

> **Never erase or overwrite `mtd0`.** It is marked `read-only` in DTS (`0x000000–0x030000`) to protect both the Realtek bootloader and factory RF calibration / MAC data.

---

## 5. Realtek Bootloader (`v554`) & `cs6c` Image Format

The Tenda AC10 uses **Realtek boot release v554** (not U-Boot).

### 16-Byte `cs6c` Header (Big-Endian)

| Offset | Size | Field | Value for AC10 |
|---|---|---|---|
| `0x00` | 4 B | Signature (`sig`) | `cs6c` (`0x63733663`) |
| `0x04` | 4 B | RAM Load / Entry Address (`start`) | `0x80A00000` |
| `0x08` | 4 B | SPI-NOR Burn Address (`burn`) | `0x00030000` |
| `0x0C` | 4 B | Payload Length (`len`) | Payload bytes following the 16-byte header |

### Checksum & RAM Map Invariants
1. **16-bit Sum Checksum:** The big-endian 16-bit word sum of `payload[0..len]` modulo `0x10000` **must equal `0x0000`**.
2. **RAM Load Address (`0x80A00000`):** Bootloader v554 loads the `cs6c` payload to `0x80A00000` and jumps to `0x80A00000`. Using `0x80500000` (from older AC10U images) fails to boot cleanly on this bootloader.
3. **LZMA Loader Address (`0x81000000`):** The self-relocating `lzma-loader` relocates to `LZMA_TEXT_START_MAIN = 0x81000000` and decompresses the kernel down to `0x80000000` (~6.5 MiB).
   - For the monolithic `tftp-factory.bin`, `0x80A00000 + payload_len` **must stay strictly below `0x81000000`** (`payload_len < 0x600000`). Since `kernel + rootfs <= 0x5D0000`, `ram_end <= 0x80FD0000 < 0x81000000` is guaranteed and asserted by `scripts/ac10-tftp-image.py`.
   - For `initramfs-kernel.bin` (which decompresses to ~19 MiB), `LZMA_TEXT_START_INITRAMFS = 0x82000000` avoids self-overwrite during decompression.
4. **Two Image Packaging Formats:**
   - **`full.bin` / `sysupgrade.bin`:** `kernel.bin` (valid `cs6c` with its own checksum) + `0xFF` padding to `0x240000` + `rootfs.bin` (SquashFS padded to 4096 + 2-byte checksum so `sum16(rootfs) == 0`). `sysupgrade.bin` appends `fwtool` board metadata (`tenda,ac10-vg`).
   - **`tftp-factory.bin`:** Single monolithic `cs6c` segment covering `kernel + 0xFF pad + 2-byte checksum fixup at 0x23FFFE + rootfs`, so the Realtek TFTP server burns `kernel` to `0x30000` and lands SquashFS byte-exact at `0x270000` in one TFTP transfer.
