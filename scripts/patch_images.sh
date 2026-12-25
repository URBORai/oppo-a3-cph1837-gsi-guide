#!/usr/bin/env bash
set -euo pipefail

# OPPO A3 (CPH1837 / MT6771) Android 10 GSI Image Patcher
# Generates:
#   1. vendor_noenc.img         - disables forceencrypt in etc/fstab.mt6771 (in-place, same byte length)
#   2. lineage17.1_audiofix.img - replaces lib/vndk-27/libtinyalsa.so with hardlink to lib/libtinyalsa.so
#   3. clean_cache.img          - 432 MB Kernel 4.4-compatible ext4 image
#   4. clean_userdata_1g.img    - 1 GB Kernel 4.4-compatible ext4 image (expand online with resize2fs)

VENDOR_IN=""
SYSTEM_IN=""
OVERLAY_APK=""
OUT_DIR="./patched"

usage() {
  cat <<EOF
Usage: $0 --vendor <backup/vendor.img> --system <gsi/lineage17.1_raw.img> [--overlay <autobrightness.apk>] [--outdir <dir>]

Requires: debugfs, e2fsck, mke2fs (from e2fsprogs), python3
EOF
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --vendor) VENDOR_IN="$2"; shift 2 ;;
    --system) SYSTEM_IN="$2"; shift 2 ;;
    --overlay) OVERLAY_APK="$2"; shift 2 ;;
    --outdir) OUT_DIR="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "Unknown argument: $1"; usage ;;
  esac
done

[[ -f "$VENDOR_IN" ]] || { echo "Error: vendor image not found: $VENDOR_IN"; exit 1; }
[[ -f "$SYSTEM_IN" ]] || { echo "Error: system image not found: $SYSTEM_IN"; exit 1; }
if [[ -n "$OVERLAY_APK" ]]; then
  [[ -f "$OVERLAY_APK" ]] || { echo "Error: overlay APK not found: $OVERLAY_APK"; exit 1; }
fi

for cmd in debugfs e2fsck mke2fs python3 truncate; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Error: missing required command: $cmd"; exit 1; }
done

mkdir -p "$OUT_DIR"

# 1. Patch vendor.img -> vendor_noenc.img
VENDOR_OUT="$OUT_DIR/vendor_noenc.img"
echo "[1/4] Creating $VENDOR_OUT (disabling forceencrypt in fstab.mt6771)..."
cp "$VENDOR_IN" "$VENDOR_OUT"
python3 - "$VENDOR_OUT" <<'PY'
import sys

path = sys.argv[1]
old = b"forceencrypt=/dev/block/platform/bootdevice/by-name/metadata,"
new = b"encryptable=/dev/block/platform/bootdevice/by-name/metadata  "
assert len(old) == len(new), "Replacement length mismatch"

with open(path, "r+b") as f:
    data = f.read()
    count = data.count(old)
    if count == 0:
        if new in data:
            print("  Already patched.")
            sys.exit(0)
        raise SystemExit("Error: forceencrypt pattern not found in vendor image!")
    patched = data.replace(old, new)
    f.seek(0)
    f.write(patched)
    print(f"  Replaced {count} occurrence(s) of forceencrypt -> encryptable.")
PY
if [[ -n "$OVERLAY_APK" ]]; then
  APK_NAME="$(basename "$OVERLAY_APK")"
  echo "  Injecting static overlay $APK_NAME into /vendor/overlay/..."
  debugfs -w "$VENDOR_OUT" >/dev/null <<EOF
cd overlay
rm $APK_NAME
write $OVERLAY_APK $APK_NAME
set_inode_field $APK_NAME uid 0
set_inode_field $APK_NAME gid 0
set_inode_field $APK_NAME mode 0100644
ea_set $APK_NAME security.selinux "u:object_r:vendor_overlay_file:s0\000"
EOF
fi
e2fsck -fn "$VENDOR_OUT" >/dev/null
echo "  Verified $VENDOR_OUT with e2fsck."

# 2. Patch system.img -> lineage17.1_audiofix.img
SYSTEM_OUT="$OUT_DIR/lineage17.1_audiofix.img"
echo "[2/4] Creating $SYSTEM_OUT (linking lib/vndk-27/libtinyalsa.so -> lib/libtinyalsa.so)..."
cp "$SYSTEM_IN" "$SYSTEM_OUT"
debugfs -w -R "rm lib/vndk-27/libtinyalsa.so" "$SYSTEM_OUT" >/dev/null
debugfs -w -R "ln lib/libtinyalsa.so lib/vndk-27/libtinyalsa.so" "$SYSTEM_OUT" >/dev/null
e2fsck -fy "$SYSTEM_OUT" >/dev/null || true
e2fsck -fn "$SYSTEM_OUT" >/dev/null
echo "  Verified $SYSTEM_OUT with e2fsck."

# 3. Build Kernel 4.4-compatible clean_cache.img (432 MB)
CACHE_OUT="$OUT_DIR/clean_cache.img"
echo "[3/4] Creating $CACHE_OUT (432 MB Kernel 4.4-compatible ext4)..."
rm -f "$CACHE_OUT"
truncate -s 432M "$CACHE_OUT"
mke2fs -t ext4 -L cache -O ^metadata_csum,^64bit,^orphan_file,^metadata_csum_seed -q "$CACHE_OUT"

# 4. Build Kernel 4.4-compatible clean_userdata_1g.img (1 GB)
USERDATA_OUT="$OUT_DIR/clean_userdata_1g.img"
echo "[4/4] Creating $USERDATA_OUT (1 GB Kernel 4.4-compatible ext4)..."
rm -f "$USERDATA_OUT"
truncate -s 1G "$USERDATA_OUT"
mke2fs -t ext4 -L userdata -O ^metadata_csum,^64bit,^orphan_file,^metadata_csum_seed -q "$USERDATA_OUT"

echo ""
echo "All images created and verified in: $OUT_DIR"
ls -lh "$VENDOR_OUT" "$SYSTEM_OUT" "$CACHE_OUT" "$USERDATA_OUT"
