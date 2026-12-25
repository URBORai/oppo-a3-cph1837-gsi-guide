# OPPO A3 (`CPH1837` / MT6771) — LineageOS 17.1 (Android 10 GSI) Full-Working Guide

[繁體中文版 (Traditional Chinese)](README.zh-TW.md)

A complete, tested guide and patching script for running **LineageOS 17.1 (Android 10, PHH Treble A-only GSI)** on the **OPPO A3 (`CPH1837`, MediaTek Helio P60 / `MT6771`)** on top of its stock **Android 8.1 (`VNDK 27`, Linux Kernel `4.4.95`)** vendor — with **SELinux Enforcing**, **built-in speaker**, **microphone**, **3.5mm headphone jack (AUX)**, **Bluetooth A2DP**, **USB audio**, **stock max brightness + native adaptive brightness**, and **full 108 GiB unencrypted storage** all working.

> **Disclaimer:** Flashing modifies device partitions and can brick your phone if done carelessly. Always make a full backup (`boot`, `vendor`, `system`, `recovery`, `seccfg`, `nvram`, `nvcfg`, `nvdata`, `persist`, `proinfo`) via `mtkclient` before modifying anything. No proprietary firmware or ROM images are distributed in this repository.

---

## Device Specifications & Version Ceiling

| Item | Detail |
| :--- | :--- |
| Model / Codename | OPPO A3 (`CPH1837`) |
| SoC | MediaTek Helio P60 (`MT6771`) |
| Stock Base | Android 8.1 Oreo / ColorOS 5.x (`VNDK 27`) |
| Linux Kernel | `4.4.95+` (`aarch64`) |
| Partition Scheme | **A-only**, non-SAR, no `super`, no `vbmeta` |
| Backlight Node | `/sys/class/leds/lcd-backlight` (`max_brightness = 2047`) |
| Headphone Jack Detection | `/dev/input/event0` (`ACCDET`) — no `/sys/class/switch/h2w` |

**Why Android 10 (LineageOS 17.1) is the practical ceiling:**
- Kernel `4.4.95` lacks eBPF / cgroup v2 required by Android 12+.
- Android 11/12+ GSIs largely dropped A-only / non-SAR support.
- Stock vendor is stuck on `VNDK 27` (OPPO never released an Android 9 base for `CPH1837`).

---

## Working Status (Verified on `lineage-17.1` `treble_arm64_avS`)

- **Working:** Auto-boot & reboot (SELinux Enforcing), touch, Wi-Fi, stock max screen brightness (`2047`), **native adaptive / auto-brightness (`MTK LIGHT` sensor)**, full 108 GiB unencrypted `/data`, **built-in speaker**, **microphone**, **3.5mm headphone jack (AUX)**, **Bluetooth A2DP**, **USB audio**, root (`su`).

---

## Key Breakthroughs & Fixes

### 1. Fixing Android 10 Audio HAL Crash (`AudioALSADriverUtility: mMixer = 0x0`)
- **Symptom:** Bootloop / stuck on LineageOS 17.1 boot animation (`StartAudioService` watchdog timeout). Logcat shows `android.hardware.audio@2.0-service-mediatek` (32-bit) failing `mixer_open(0)` → `mMixer = 0x0` → `AUD_ASSERT(mMixer != __null)`.
- **Root Cause:** Under Android 10, the 32-bit MediaTek Audio HAL (`audio.primary.mt6771.so`) loads `/system/lib/vndk-27/libtinyalsa.so` (23,908 bytes), which fails `mixer_open(0)` on this Kernel 4.4 / Android 10 combination — whereas Android 10's own `/system/lib/libtinyalsa.so` (28,228 bytes) opens `mt-snd-card` cleanly and exports all required symbols.
- **Fix:** Keep stock `audio.primary.mt6771.so` and stock `audio_policy_configuration.xml` untouched in `vendor`. Inside the Android 10 GSI `system.img`, replace `/system/lib/vndk-27/libtinyalsa.so` with a hard link to `/system/lib/libtinyalsa.so` (preserving `0644` and `u:object_r:system_lib_file:s0`), then run `e2fsck -fy`.

### 2. Fixing 3.5mm Headphone Jack / AUX Detection
- **Symptom:** Plugging in headphones or an AUX cable does nothing; audio stays on the speaker.
- **Root Cause:** `CPH1837` has no `/sys/class/switch/h2w` node; jack insertion is reported via `/dev/input/event0` (`ACCDET`).
- **Fix:** Enable PHH's alternate headset detection and **reboot**:
  ```bash
  adb shell 'su -c "setprop persist.sys.overlay.devinputjack true"'
  ```
  *(Or enable **Settings → Phh Treble Settings → Misc features → Use alternate way to detect headsets** and reboot.)*

### 3. Fixing Dim Screen Brightness & Enabling Native Auto-Brightness
- **Dim Brightness (1/8 Max):** PHH's `/system/bin/rw-system.sh` lists sibling MT6771 OPPO/Realme models (`CPH1859`, `CPH1861`, `RMX1811`) but misses `CPH1837`. Do **not** write directly to `/sys/class/leds/lcd-backlight/brightness`; set the PHH property instead:
  ```bash
  adb shell 'su -c "setprop persist.sys.qcom-brightness 2047"'
  ```
- **Native Auto-Brightness (`mUseSoftwareAutoBrightnessConfig=false`):** The `MTK LIGHT` sensor works out of the box, but PHH GSI lacks a device overlay for `CPH1837`, so software auto-brightness is disabled. Additionally, the stock OPPO kernel blocks live remounting of `/system` and `/vendor` (`[OPPO]System partition is not permitted to be mounted as readwrite`).
  - **Fix:** Build the included static RRO overlay (`overlay/autobrightness/`, derived from OPPO A3's stock 11-bit auto-brightness curve mapped to `10..255` → `2047` full brightness) with `aapt2` + `apksigner`, then inject it offline into `vendor_noenc.img` via `./scripts/patch_images.sh --overlay <apk>` (preserving `0644` and `u:object_r:vendor_overlay_file:s0`) and flash `vendor`.

### 4. Disabling Force Encryption (`vendor/etc/fstab.mt6771`)
- Stock `userdata` uses OPPO FDE (`forceencrypt=...`), causing `vold` to fail mounting `/data` on GSI.
- Patch `forceencrypt=/dev/block/platform/bootdevice/by-name/metadata,` to equal-length `encryptable=/dev/block/platform/bootdevice/by-name/metadata  ` in `vendor.img`.

### 5. Avoiding `boot.img` Orange State Hang & `cache`/`userdata` Wiping Loop
- **Do NOT modify `boot.img` header/cmdline** — OPPO's bootloader rejects modified `boot.img` and hangs at Orange State. Keep stock `boot.img`.
- **Do NOT just erase `cache` or `userdata` to zeros:**
  - `fstab.mt6771` lacks `formattable` on `/cache`; zeroed `cache` fails `mount_all` and stops `zygote` from starting.
  - Zeroed `userdata` kicks the phone into an infinite stock Recovery `Orange State → Wiping` loop.
- **Fix:** Flash pre-formatted Kernel 4.4-compatible ext4 images (`-O ^metadata_csum,^64bit,^orphan_file,^metadata_csum_seed`) for `cache` (432 MB) and `userdata` (1 GB), erase `para` & `metadata`, then expand `/data` online after booting:
  ```bash
  adb shell 'su -c "resize2fs /dev/block/mmcblk0p44"'
  ```

---

## Step-by-Step Installation

### Prerequisites
- Linux host with `e2fsprogs` (`debugfs`, `e2fsck`, `mke2fs`), `python3`, `adb`, and [`bkerler/mtkclient`](https://github.com/bkerler/mtkclient).
- A-only ARM64 Android 10 GSI (tested with AndyYan's `lineage-17.1-*-UNOFFICIAL-treble_arm64_avS.img`, decompressed to raw ext4).

### 1. Unlock Bootloader & Back Up Stock Partitions (`mtkclient`)
Enter **BROM mode**: power off completely, hold **Vol Up + Vol Down**, and plug in USB for ~3 seconds.

```bash
# Back up critical partitions first!
python mtk.py r boot,vendor,system,recovery,seccfg,nvram,nvcfg,nvdata,persist,proinfo \
  backup/boot.img,backup/vendor.img,backup/system.img,backup/recovery.img,backup/seccfg.img,backup/nvram.img,backup/nvcfg.img,backup/nvdata.img,backup/persist.img,backup/proinfo.img

# Unlock bootloader (seccfg)
python mtk.py da seccfg unlock
```

### 2. Patch Images Using the Included Script
```bash
./scripts/patch_images.sh \
  --vendor /path/to/backup/vendor.img \
  --system /path/to/gsi/lineage17.1_raw.img \
  --outdir /path/to/patched
```
This generates:
- `patched/vendor_noenc.img`
- `patched/lineage17.1_audiofix.img`
- `patched/clean_cache.img`
- `patched/clean_userdata_1g.img`

### 3. Flash via `mtkclient`
```bash
python mtk.py w boot,vendor,system,cache,userdata \
  backup/boot.img,patched/vendor_noenc.img,patched/lineage17.1_audiofix.img,patched/clean_cache.img,patched/clean_userdata_1g.img

python mtk.py e para,metadata
```
Unplug USB and hold **Power** (~10–12 seconds if needed to exit DA mode). The phone will pass Orange State and boot directly into LineageOS 17.1.

### 4. Post-Boot Setup (Storage, Brightness, 3.5mm Jack, Bluetooth)
Enable **USB Debugging** in Developer Options, connect USB, and run:
```bash
adb shell 'su -c "
resize2fs /dev/block/mmcblk0p44
setprop persist.sys.qcom-brightness 2047
setprop persist.sys.overlay.devinputjack true
"'
```
Optional Bluetooth audio settings (**Settings → Phh Treble Settings → Misc features**):
- **Bluetooth workarounds** → `Mediatek`
- **Force-disable A2DP offload** → `ON`

**Reboot once** so `persist.sys.overlay.devinputjack=true` takes effect for the 3.5mm jack.

---

## Restoring Stock ColorOS
```bash
python mtk.py w boot,vendor,system,cache \
  backup/boot.img,backup/vendor.img,backup/system.img,patched/clean_cache.img
python mtk.py e para,metadata,userdata
# Optional (only after confirming stock boots cleanly):
# python mtk.py w seccfg backup/seccfg.img
```
