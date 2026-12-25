#!/usr/bin/env bash
# Build the Blooming kernel for Zijin while presenting the stock A14 release
# string to vendor modules. This script only builds artifacts; it never flashes.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
KERNEL_DIR="${KERNEL_DIR:-$ROOT}"
TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-$ROOT/toolchain}"
OUT_DIR="${OUT_DIR:-$ROOT/out}"
DIST_DIR="${DIST_DIR:-$ROOT/dist}"
JOBS="${JOBS:-$(nproc)}"
BUILD_MODULES="${BUILD_MODULES:-0}"

# Expected release of stock HyperOS OS1.0.12.0.ULPCNXM (Android 14).
TARGET_KERNEL_VERSION="${TARGET_KERNEL_VERSION:-5.4.274}"
TARGET_LOCALVERSION="${TARGET_LOCALVERSION:--qgki-g07a0d7446d58}"
TARGET_RELEASE="$TARGET_KERNEL_VERSION$TARGET_LOCALVERSION"

export ARCH=arm64
export SUBARCH=arm64
export TARGET_PRODUCT=zijin
export LLVM=1
export LLVM_IAS=1
export CC=clang
export LD=ld.lld
export AR=llvm-ar
export NM=llvm-nm
export OBJCOPY=llvm-objcopy
export OBJDUMP=llvm-objdump
export STRIP=llvm-strip
export READELF=llvm-readelf
export HOSTCC=/usr/bin/gcc
export HOSTCXX=/usr/bin/g++
export HOSTLD=/usr/bin/ld
export HOSTAR=/usr/bin/ar
export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-builder}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-pangu-build-component-vendor-430714-slp6z-8hr12-f91r5}"
export KBUILD_BUILD_VERSION="${KBUILD_BUILD_VERSION:-1}"
export KBUILD_BUILD_TIMESTAMP="${KBUILD_BUILD_TIMESTAMP:-Wed Feb 12 08:26:37 UTC 2025}"
export KBUILD_BUILD_UTS_VERSION="${KBUILD_BUILD_UTS_VERSION:-#1 SMP PREEMPT $KBUILD_BUILD_TIMESTAMP f2fs-hash:f16cacf9aa}"
export KBUILD_BUILD_COMPILER="${KBUILD_BUILD_COMPILER:-Android (6877366 based on r383902b1) clang version 11.0.2 (https://android.googlesource.com/toolchain/llvm-project b397f81060ce6d701042b782172ed13bee898b79), LLD 11.0.2 (https://android.googlesource.com/toolchain/llvm-project b397f81060ce6d701042b782172ed13bee898b79)}"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(date -u -d "$KBUILD_BUILD_TIMESTAMP" +%s)}"
export LC_ALL=C TZ=UTC

MAKE_ARGS=(
  O="$OUT_DIR"
  ARCH=arm64
  SUBARCH=arm64
  LLVM=1
  LLVM_IAS=1
  CC=clang
  LD=ld.lld
  AR=llvm-ar
  NM=llvm-nm
  OBJCOPY=llvm-objcopy
  OBJDUMP=llvm-objdump
  STRIP=llvm-strip
  READELF=llvm-readelf
  HOSTCC=/usr/bin/gcc
  HOSTCXX=/usr/bin/g++
  HOSTLD=/usr/bin/ld
  HOSTAR=/usr/bin/ar
  TARGET_PRODUCT=zijin
  KERNELVERSION="$TARGET_KERNEL_VERSION"
  LOCALVERSION=
)

# qcacld's built-in/resident path leaves one static helper unused in
# wlan_hdd_main.c when compiled with this clang; upstream Miku builds it as a
# module and never sees that warning as an error. Keep all real diagnostics
# visible, but do not let warning-as-error stop this bring-up build.
export KCFLAGS="${KCFLAGS:--Wno-error}"
MAKE_ARGS+=(KCFLAGS="$KCFLAGS")

log() { printf '\n[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }
die() { printf '\n[FATAL] %s\n' "$*" >&2; exit 1; }

[ -d "$KERNEL_DIR" ] || die "kernel source missing: $KERNEL_DIR"
[ -x "$TOOLCHAIN_DIR/bin/clang" ] || die "clang missing: $TOOLCHAIN_DIR/bin/clang"
[ -x "$TOOLCHAIN_DIR/bin/ld.lld" ] || die "ld.lld missing: $TOOLCHAIN_DIR/bin/ld.lld"
[ -f "$KERNEL_DIR/arch/arm64/configs/gki_defconfig" ] || die "gki_defconfig missing"
[ -f "$KERNEL_DIR/arch/arm64/configs/vendor/lahaina_GKI.config" ] || die "lahaina_GKI.config missing"
[ -f "$KERNEL_DIR/arch/arm64/configs/vendor/lahaina_QGKI.config" ] || die "lahaina_QGKI.config missing"
[ -f "$KERNEL_DIR/arch/arm64/configs/vendor/zijin_QGKI.config" ] || die "zijin_QGKI.config missing"
[ -f "$KERNEL_DIR/scripts/kconfig/merge_config.sh" ] || die "merge_config.sh missing"

# Keep the real LLVM tools first. Host tools are pinned to /usr/bin so the
# Android toolchain cannot redirect host compilation.
export PATH="$TOOLCHAIN_DIR/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
hash -r
log "kernel source: $(git -C "$KERNEL_DIR" rev-parse HEAD 2>/dev/null || echo no-git)"
log "toolchain: $(clang --version | head -1)"
log "target UTS release: $TARGET_RELEASE"
log "output: $OUT_DIR  artifacts: $DIST_DIR  jobs: $JOBS"

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR" "$DIST_DIR"
cd "$KERNEL_DIR"

# Recreate the official QGKI configuration path:
#   gki_defconfig -> lahaina_GKI.config (=m -> =y) -> lahaina_QGKI.config
# then layer the device fragment on top. This mirrors
# scripts/gki/generate_defconfig.sh and adds Zijin's missing device options.
log "stage 1/5: gki_defconfig"
make "${MAKE_ARGS[@]}" gki_defconfig
sed 's/=m$/=y/g' arch/arm64/configs/vendor/lahaina_GKI.config \
  > "$OUT_DIR/lahaina_GKI_allyes.config"

log "stage 2/5: merge platform and Zijin fragments"
scripts/kconfig/merge_config.sh -m -O "$OUT_DIR" "$OUT_DIR/.config" \
  "$OUT_DIR/lahaina_GKI_allyes.config" \
  arch/arm64/configs/vendor/lahaina_QGKI.config \
  arch/arm64/configs/vendor/zijin_QGKI.config

# Boot/ABI-critical overrides. LOCALVERSION_AUTO is disabled and LOCALVERSION=
# is passed on make's command line so scripts/setlocalversion cannot append a
# git suffix or a '+' to the exact stock release string.
scripts/config --file "$OUT_DIR/.config" \
  --set-str LOCALVERSION "$TARGET_LOCALVERSION" \
  --disable LOCALVERSION_AUTO \
  --enable MODVERSIONS \
  --enable MODULE_UNLOAD \
  --enable PREEMPT \
  --enable IKCONFIG \
  --enable IKCONFIG_PROC \
  --enable CFI_CLANG_SHADOW \
  --enable CMDLINE_EXTEND \
  --set-str CMDLINE "ramoops_memreserve=4M"

# Stock A14 leaves the outdated QPNP LDO vibrator off: on Zijin, the
# AW862XX haptic driver itself owns the vibrator LED class.  Leaving the
# QPNP LDO driver enabled takes over /sys/class/leds/vibrator and makes the
# vendor vibrator HAL talk to the wrong device.
scripts/config --file "$OUT_DIR/.config" --disable LEDS_QPNP_VIBRATOR_LDO

# The first run showed that stock A14 vendor modules cannot be loaded: their
# vermagic matches, but 475 of msm_drm's 736 symbol CRCs differ (including
# module_layout). Unlike the Mi 11 reference build, we can avoid those stock
# modules by compiling Blooming's target drivers into Image.gz itself.
# These are the device drivers normally loaded as modules on Zijin; building
# them in also removes any dependence on vendor_boot's msm_drm.ko for display.
if [ "${BUILD_MONOLITHIC:-1}" = "1" ]; then
  log "enabling Zijin touch, biometrics, charging, wireless and related drivers in-tree"
  scripts/config --file "$OUT_DIR/.config" \
    --enable FINGERPRINT_GOODIX_FOD \
    --enable TOUCHSCREEN_GOODIX_BRL_9916 \
    --enable TOUCHSCREEN_SYNAPTICS_TCM_CORE \
    --enable TOUCHSCREEN_SYNAPTICS_TCM_DEVICE \
    --enable TOUCHSCREEN_SYNAPTICS_TCM_DIAGNOSTIC \
    --enable TOUCHSCREEN_SYNAPTICS_TCM_REFLASH \
    --enable TOUCHSCREEN_SYNAPTICS_TCM_S3908P \
    --enable TOUCHSCREEN_SYNAPTICS_TCM_SPI \
    --enable TOUCHSCREEN_SYNAPTICS_TCM_TESTING \
    --enable TOUCHSCREEN_XIAOMI_TOUCHFEATURE \
    --enable QTI_BATTERY_CHARGER_ODIN \
    --enable CNSS2 \
    --enable CNSS_QMI_SVC \
    --enable ICNSS2 \
    --enable QCA_CLD_WLAN \
    --enable MI_HARDWARE_ID \
    --enable LEDS_QTI_FLASH \
    --enable IR_SPI \
    --enable MSM_BT_POWER \
    --enable BTFM_SLIM \
    --enable SLIMBUS \
    --enable SLIMBUS_MSM_NGD
fi

log "stage 3/5: olddefconfig"
make "${MAKE_ARGS[@]}" olddefconfig
cp -f "$OUT_DIR/.config" "$DIST_DIR/kernel.config"

for required in \
  'CONFIG_MODVERSIONS=y' \
  'CONFIG_MODULE_UNLOAD=y' \
  'CONFIG_PREEMPT=y' \
  'CONFIG_LTO_CLANG=y' \
  'CONFIG_CFI_CLANG=y' \
  'CONFIG_IKCONFIG=y' \
  'CONFIG_IKCONFIG_PROC=y' \
  '# CONFIG_LOCALVERSION_AUTO is not set' \
  '# CONFIG_LEDS_QPNP_VIBRATOR_LDO is not set' \
  'CONFIG_CMDLINE_EXTEND=y'; do
  grep -Fqx "$required" "$OUT_DIR/.config" || die "missing required config: $required"
done
grep -Fqx "CONFIG_LOCALVERSION=\"$TARGET_LOCALVERSION\"" "$OUT_DIR/.config" \
  || die "CONFIG_LOCALVERSION was not written as requested"
if [ "${BUILD_MONOLITHIC:-1}" = "1" ]; then
  for required in \
    'CONFIG_FINGERPRINT_GOODIX_FOD=y' \
    'CONFIG_TOUCHSCREEN_SYNAPTICS_TCM_CORE=y' \
    'CONFIG_TOUCHSCREEN_SYNAPTICS_TCM_S3908P=y' \
    'CONFIG_TOUCHSCREEN_GOODIX_BRL_9916=y' \
    'CONFIG_TOUCHSCREEN_XIAOMI_TOUCHFEATURE=y' \
    'CONFIG_QTI_BATTERY_CHARGER_ODIN=y' \
    'CONFIG_ICNSS2=y' \
    'CONFIG_QCA_CLD_WLAN=y'; do
    grep -Fqx "$required" "$OUT_DIR/.config" || die "built-in driver was reverted: $required"
  done
fi

# olddefconfig updates .config but does not synchronise the generated
# include/config/auto.conf that scripts/setlocalversion sources.  Without
# this step 'make kernelrelease' sees the previous gki_defconfig and appends
# the git hash/'-dirty' suffix.  syncconfig is the internal Kbuild target used
# by prepare and by the normal build dependency chain.
log "stage 3b/5: syncconfig (refresh include/config/auto.conf)"
make "${MAKE_ARGS[@]}" syncconfig
ACTUAL_RELEASE="$(make -s "${MAKE_ARGS[@]}" kernelrelease)"
log "make kernelrelease: $ACTUAL_RELEASE"
[ "$ACTUAL_RELEASE" = "$TARGET_RELEASE" ] \
  || die "release mismatch: got '$ACTUAL_RELEASE', expected '$TARGET_RELEASE'"

log "stage 4/5: build Image.gz (-j$JOBS)"
make "${MAKE_ARGS[@]}" -j"$JOBS" Image.gz

if [ "$BUILD_MODULES" = "1" ]; then
  log "stage 5/5: build modules (-j$JOBS)"
  make "${MAKE_ARGS[@]}" -j"$JOBS" modules
  if command -v llvm-strip >/dev/null 2>&1; then
    log "stripping debug sections from $(find "$OUT_DIR" -type f -name '*.ko' | wc -l) modules"
    find "$OUT_DIR" -type f -name '*.ko' -exec llvm-strip --strip-debug {} +
  fi
  find "$OUT_DIR" -type f -name '*.ko' -print0 \
    | tar --null -T - -czf "$DIST_DIR/kernel-modules.tar.gz"
else
  log "stage 5/5: modules skipped (stock A14 modules are the first test target)"
fi

log "collecting artifacts"
cp -v "$OUT_DIR/arch/arm64/boot/Image" "$DIST_DIR/"
cp -v "$OUT_DIR/arch/arm64/boot/Image.gz" "$DIST_DIR/"
cp -v "$OUT_DIR/System.map" "$DIST_DIR/"
cp -v "$OUT_DIR/Module.symvers" "$DIST_DIR/"
cp -v "$OUT_DIR/.config" "$DIST_DIR/kernel.config"
cp -v "$OUT_DIR/include/generated/utsrelease.h" "$DIST_DIR/utsrelease.h"
cp -v "$OUT_DIR/include/generated/compile.h" "$DIST_DIR/compile.h"
(cd "$DIST_DIR" && sha256sum Image Image.gz Module.symvers kernel.config > SHA256SUMS)

python3 "$HERE/check_abi.py" \
  --metadata "$HERE/data/stock_a14_modules.json" \
  --symvers "$OUT_DIR/Module.symvers" \
  --config "$OUT_DIR/.config" \
  --release "$TARGET_RELEASE" \
  --system-map "$OUT_DIR/System.map" \
  --out "$DIST_DIR/stock-abi-report.json" \
  | tee "$DIST_DIR/stock-abi-report.txt"

log "done"
ls -lh "$DIST_DIR"
