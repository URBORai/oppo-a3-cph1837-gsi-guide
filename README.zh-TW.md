# OPPO A3 (`CPH1837` / MT6771) — LineageOS 17.1 (Android 10 GSI) 全功能刷機指南

[English Version](README.md)

本專案紀錄在 **OPPO A3（`CPH1837`，MediaTek Helio P60 / `MT6771`）** 的原廠 **Android 8.1（`VNDK 27`、Linux 核心 `4.4.95`）** 底層上，透過 `mtkclient` 解鎖並成功穩定運行 **LineageOS 17.1（Android 10 A-only GSI）** 的完整解法與自動修補腳本。

目前實測在 **SELinux Enforcing** 下，**內建喇叭、麥克風、3.5mm 耳機孔（AUX）、藍牙耳機（A2DP）、USB 音效、原廠最大亮度（`2047`）與系統原生自動調整亮度、完整 108 GiB 未加密空間** 全部正常運作。

> **免責聲明**：刷機有風險，操作前請務必先用 `mtkclient` 完整備份 `boot`、`vendor`、`system`、`recovery`、`seccfg`、`nvram`、`nvcfg`、`nvdata`、`persist`、`proinfo`。本儲存庫不包含任何原廠韌體或系統映像檔，僅提供教學與修補腳本。

---

## 核心突破與踩坑解法

1. **根治 Android 10 內建喇叭崩潰（`AudioALSADriverUtility: mMixer = 0x0`）**
   - **現象**：開機卡在藍色動畫（`StartAudioService` Watchdog 重啟），logcat 顯示 32-bit `android.hardware.audio@2.0-service-mediatek` 呼叫 `mixer_open(0)` 回傳 `NULL`。
   - **原因**：`audio.primary.mt6771.so` 載入 `/system/lib/vndk-27/libtinyalsa.so`（23,908 bytes）在 Android 10 下打不開音效卡，但 Android 10 原生的 `/system/lib/libtinyalsa.so`（28,228 bytes）卻能正常開啟 `mt-snd-card`（124 個控制項）且匯出符號完全相容。
   - **解法**：**完整保留原廠 `vendor` 裡的 `audio.primary.mt6771.so` 與 `audio_policy_configuration.xml`**，只將 `system.img` 中的 `lib/vndk-27/libtinyalsa.so` 替換為指向 `lib/libtinyalsa.so` 的硬連結（保留權限 `0644` 與 `u:object_r:system_lib_file:s0`）。

2. **修復 3.5mm 耳機孔（AUX）插入無反應**
   - **原因**：OPPO A3 核心沒有 `/sys/class/switch/h2w`，而是走 `/dev/input/event0`（`ACCDET`）。
   - **解法**：執行 `adb shell 'su -c "setprop persist.sys.overlay.devinputjack true"'`（或在 **Phh Treble Settings → Misc features** 開啟 **Use alternate way to detect headsets**），**重開機後生效**。

3. **修復螢幕亮度過暗與啟用系統原生自動調整亮度**
   - **最大亮度恢復（`2047`）**：PHH 的 `rw-system.sh` 漏列 `CPH1837`，不要直接寫 `/sys/class/leds/lcd-backlight/brightness`，執行 `adb shell 'su -c "setprop persist.sys.qcom-brightness 2047"'` 即可。
   - **啟用原生自動亮度（`mUseSoftwareAutoBrightnessConfig=false`）**：硬體 `MTK LIGHT` 感測器正常，但 PHH GSI 缺少 `CPH1837` 裝置 Overlay 導致系統停用自動亮度，且 OPPO 原廠核心會在開機後禁止 remount `system`/`vendor`（`[OPPO]System partition is not permitted to be mounted as readwrite`）。
   - **解法**：將本專案 `overlay/autobrightness/`（取自 OPPO A3 原廠 11-bit 自動亮度曲線，對應至 `10..255` → 全亮 `2047`）以 `aapt2` + `apksigner` 編譯簽署成靜態 Overlay APK，並透過 `./scripts/patch_images.sh --overlay <apk>` 離線寫入 `vendor_noenc.img` 的 `/overlay/`（保留 `0644` 與 `u:object_r:vendor_overlay_file:s0`）後刷入 `vendor` 分區即可（若已安裝系統，單獨刷 `vendor` 不會動到 `userdata` 資料）。

4. **避開加密失敗、Wiping 循環與 Orange State 卡死**
   - **不可修改 `boot.img`**（改 header/cmdline 會被 OPPO bootloader 擋在 Orange State）。
   - `vendor/etc/fstab.mt6771` 需將 `forceencrypt=` 改為等長的 `encryptable=`。
   - 不可將 `cache` 或 `userdata` 直接清空成全 0，需刷入相容 Kernel 4.4 的乾淨 ext4 映像檔（關閉 `metadata_csum`、`64bit`、`orphan_file`、`metadata_csum_seed`），進桌面後再線上執行 `resize2fs /dev/block/mmcblk0p44` 擴回完整 108 GiB。

---

## 快速使用流程

### 1. 備份與解鎖（`mtkclient`）
進入 **BROM 模式**：完全關機 → 按住 **音量上 + 音量下** 不放 → 插入 USB 線約 3 秒。

```bash
python mtk.py r boot,vendor,system,recovery,seccfg,nvram,nvcfg,nvdata,persist,proinfo \
  backup/boot.img,backup/vendor.img,backup/system.img,backup/recovery.img,backup/seccfg.img,backup/nvram.img,backup/nvcfg.img,backup/nvdata.img,backup/persist.img,backup/proinfo.img

python mtk.py da seccfg unlock
```

### 2. 執行修補腳本產生映像檔
```bash
./scripts/patch_images.sh \
  --vendor /path/to/backup/vendor.img \
  --system /path/to/gsi/lineage17.1_raw.img \
  --outdir /path/to/patched
```

### 3. 刷入並開機
```bash
python mtk.py w boot,vendor,system,cache,userdata \
  backup/boot.img,patched/vendor_noenc.img,patched/lineage17.1_audiofix.img,patched/clean_cache.img,patched/clean_userdata_1g.img

python mtk.py e para,metadata
```
拔掉 USB 線、長按電源鍵開機進入桌面。

### 4. 開機後補齊空間、亮度與 3.5mm 偵測
開啟開發人員選項與 USB 偵錯後執行：
```bash
adb shell 'su -c "
resize2fs /dev/block/mmcblk0p44
setprop persist.sys.qcom-brightness 2047
setprop persist.sys.overlay.devinputjack true
"'
```
藍牙耳機建議至 **設定 → Phh Treble Settings → Misc features** 開啟：
- **Bluetooth workarounds** → `Mediatek`
- **Force-disable A2DP offload** → 開啟

設定完**重開機一次**，即可同時享受內建喇叭、3.5mm AUX、藍牙與原廠亮度！
