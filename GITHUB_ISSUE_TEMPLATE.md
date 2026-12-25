# Title:
OPPO A3 (CPH1837 / MT6771, Android 8.1 VNDK 27) — Working Android 10 GSI fixes (Backlight, ACCDET 3.5mm jack, MTK mMixer=0x0 audio fix)

# Body:
### Device Info
- **Device:** OPPO A3 (`CPH1837`)
- **SoC:** MediaTek Helio P60 (`MT6771`)
- **Stock Vendor:** Android 8.1 / ColorOS 5.x (`VNDK 27`, Linux Kernel `4.4.95+`, A-only non-SAR)
- **Tested GSI:** LineageOS 17.1 (`treble_arm64_avS`, Android 10, SELinux Enforcing)

### Findings & Fixes for `CPH1837`

1. **Backlight max brightness (`rw-system.sh` missing `CPH1837`)**
   - Hardware `/sys/class/leds/lcd-backlight/max_brightness` is `2047`, but `CPH1837` is missing from the OPPO/Realme MT6771 list (`CPH1859`, `CPH1861`, `RMX1811`) in `rw-system.sh`.
   - Setting `persist.sys.qcom-brightness=2047` restores full stock brightness.

2. **3.5mm Headphone Jack Detection (`ACCDET`)**
   - `CPH1837` has no `/sys/class/switch/h2w`; jack events come from `/dev/input/event0` (`ACCDET`).
   - Setting `persist.sys.overlay.devinputjack=true` (and rebooting) makes 3.5mm headphones / AUX work properly.

3. **Audio HAL `mMixer = 0x0` crash on Android 10 with MTK VNDK 27**
   - Stock 32-bit `android.hardware.audio@2.0-service-mediatek` + `audio.primary.mt6771.so` crashes in a bootloop (`AudioALSADriverUtility: mMixer = 0x0` / `AUD_ASSERT(mMixer != __null)`) when linked against `/system/lib/vndk-27/libtinyalsa.so` (23,908 bytes) on Android 10, even with SELinux Permissive.
   - Replacing `/system/lib/vndk-27/libtinyalsa.so` with Android 10's 32-bit `/system/lib/libtinyalsa.so` (28,228 bytes) completely resolves `mMixer = 0x0` under **SELinux Enforcing**, restoring built-in speaker, microphone, 3.5mm jack, Bluetooth A2DP (with `Mediatek` BT workaround + `Force-disable A2DP offload`), and USB audio without touching `vendor` audio blobs.

### Full Guide & Patch Script
<!-- Replace with your GitHub repository URL after pushing -->
https://github.com/<YOUR_GITHUB_USERNAME>/oppo-a3-cph1837-gsi-guide
