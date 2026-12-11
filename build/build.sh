#!/bin/bash
# Build the Android libmpv JARs with FFmpeg 7.1 + libaribcaption + mpv 0.39,
# the same caption stack as the Windows build (tool/libmpv/README.md,
# Windows section). Run on Linux (WSL2 Ubuntu 24.04 is what this was
# written against), from anywhere:
#
#   bash tool/libmpv/android-aribcaption/build.sh
#
# Environment:
#   TMHB_WORK   work directory (default ~/tmhb-libmpv-android). Keep it on
#               the Linux filesystem, not under /mnt/<drive>.
#   TMHB_ARCHS  space-separated subset of "armv7l arm64 x86 x86_64"
#               (default: all four; the app needs all four JARs).
#   TMHB_ONLY   rebuild just this target without its dependencies
#               (e.g. TMHB_ONLY=mpv after fixing the mpv stage).
#   TMHB_VERIFY_ONLY=1  skip building; only verify and package what
#               prefix/ already holds.
#
# Output: $TMHB_WORK/artifacts/default-<abi>.jar and md5.txt.
#
# Nothing in the repository's other libmpv files is touched: upstream
# media-kit/libmpv-android-video-build is cloned at the commit the
# existing arib-android.patch targets, and this script overlays it:
#   - include/depinfo.sh: an appended block overrides v_ffmpeg and the
#     dependency arrays (FFmpeg gains libaribcaption, mpv gains libplacebo,
#     which mpv >= 0.38 requires).
#   - deps/ffmpeg, deps/mpv, deps/libplacebo, deps/libaribcaption are
#     cloned at the pinned versions BEFORE download-deps.sh runs, which
#     skips directories that already exist.
#   - scripts/{libaribcaption,libplacebo,mpv}.sh are copied from this
#     directory (upstream's mpv.sh passes -Dlibplacebo=disabled, an
#     option mpv 0.39 no longer has).
#   - flavors/default.sh gains --enable-libaribcaption and
#     --enable-decoder=libaribcaption, then becomes scripts/ffmpeg.sh
#     exactly as upstream's bundle_default.sh does.
#   - mpv's player/client.c gains mpv_lavc_set_java_vm(): media_kit's
#     AndroidHelper calls it to hand the JavaVM to the statically linked
#     libavcodec (MediaCodec). Upstream adds it with a patch whose
#     context no longer matches mpv 0.39, so it is appended instead.
#   - build.sh's "sudo chmod" becomes "chmod".
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${TMHB_WORK:-$HOME/tmhb-libmpv-android}"
ARCHS="${TMHB_ARCHS:-armv7l arm64 x86 x86_64}"

MK_REPO=https://github.com/media-kit/libmpv-android-video-build.git
MK_COMMIT=1ecf510
V_FFMPEG=7.1.5
V_MPV=v0.39.0
V_LIBPLACEBO=v7.349.0
LIBARIBCAPTION_COMMIT=d59c9d6403645dd7e8098b02b887a6723b15259b
# The helper .so in each JAR is media-kit's own code, unrelated to
# captions; it is taken unchanged from the stock v1.1.7 JARs, as for the
# libaribb24 build.
STOCK_JAR_BASE=https://github.com/media-kit/libmpv-android-video-build/releases/download/v1.1.7

abi_of() {
  case "$1" in
    armv7l) echo armeabi-v7a ;;
    arm64) echo arm64-v8a ;;
    x86) echo x86 ;;
    x86_64) echo x86_64 ;;
    *) echo "unknown arch $1" >&2; exit 1 ;;
  esac
}

# Per-arch build directory suffix, as upstream build.sh's ndk_suffix.
suffix_of() {
  case "$1" in
    armv7l) echo "" ;;
    arm64) echo -arm64 ;;
    x86) echo -x86 ;;
    x86_64) echo -x64 ;;
  esac
}

mkdir -p "$WORK"
cd "$WORK"

# ------------------------------------------------------------ source tree
if [ ! -d mk/.git ]; then
  git clone "$MK_REPO" mk
  git -C mk checkout "$MK_COMMIT"
fi
BS="$WORK/mk/buildscripts"
cd "$BS"

if ! grep -q '^# tmhb-aribcaption' include/depinfo.sh; then
  cat >>include/depinfo.sh <<EOF

# tmhb-aribcaption: FFmpeg 7.1 + libaribcaption, mpv 0.39 + libplacebo
v_ffmpeg=$V_FFMPEG
dep_libaribcaption=(freetype)
dep_libplacebo=()
dep_ffmpeg=(mbedtls dav1d libxml2 libaribcaption)
dep_mpv=(ffmpeg libass libplacebo)
EOF
fi

sed -i 's/sudo chmod +x \$BUILDSCRIPT/chmod +x $BUILDSCRIPT/' build.sh
if grep -q 'sudo chmod' build.sh; then
  echo "build.sh still calls sudo chmod" >&2; exit 1
fi

cp "$HERE/libaribcaption.sh" "$HERE/libplacebo.sh" "$HERE/mpv.sh" scripts/
chmod +x scripts/*.sh

# ------------------------------------------------------------ SDK / NDK
if [ ! -d "sdk/android-sdk-linux/ndk" ]; then
  if ! TRAVIS=1 ./include/download-sdk.sh; then
    # A fresh SDK can ask for more than the one license the script
    # answers; accept them all and retry once.
    SDKM=sdk/android-sdk-linux/cmdline-tools/bin/sdkmanager
    [ -x "$SDKM" ] || SDKM=sdk/android-sdk-linux/cmdline-tools/latest/bin/sdkmanager
    { yes || true; } | "$SDKM" --sdk_root="$BS/sdk/android-sdk-linux" --licenses >/dev/null
    TRAVIS=1 ./include/download-sdk.sh
  fi
fi

# ------------------------------------------------------------ sources
mkdir -p deps
cd deps
[ -d ffmpeg ] || git clone --depth 1 --branch "n$V_FFMPEG" https://github.com/FFmpeg/FFmpeg.git ffmpeg
[ -d mpv ] || git clone --depth 1 --branch "$V_MPV" https://github.com/mpv-player/mpv.git mpv
[ -d libplacebo ] || git clone --depth 1 --branch "$V_LIBPLACEBO" --recursive --shallow-submodules https://github.com/haasn/libplacebo.git libplacebo
if [ ! -d libaribcaption ]; then
  git clone https://github.com/xqq/libaribcaption.git libaribcaption
  git -C libaribcaption checkout "$LIBARIBCAPTION_COMMIT"
fi
cd ..
./include/download-deps.sh

# Upstream's FFmpeg patches (DASH/HLS fixes, unrelated to captions) were
# written against 6.0. Apply each that still applies; report the rest.
# Upstream's mpv patch is replaced by the append below.
for p in patches/ffmpeg/*.patch; do
  if git -C deps/ffmpeg apply --check "$BS/$p" 2>/dev/null; then
    git -C deps/ffmpeg apply "$BS/$p"
    echo "applied $p"
  elif git -C deps/ffmpeg apply --check --reverse "$BS/$p" 2>/dev/null; then
    echo "already applied: $p"
  else
    echo "WARNING: $p does not apply to FFmpeg $V_FFMPEG, skipped"
  fi
done

if ! grep -q 'mpv_lavc_set_java_vm' deps/mpv/player/client.c; then
  cat >>deps/mpv/player/client.c <<'EOF'

// tmhb: exported for media_kit's AndroidHelper, which hands the JavaVM
// to the statically linked libavcodec through this (MediaCodec needs it).
// Same function as media-kit's mpv_lavc_set_java_vm.patch.
#include <libavcodec/jni.h>
__attribute__((visibility("default"))) int mpv_lavc_set_java_vm(void *vm);
int mpv_lavc_set_java_vm(void *vm)
{
    return av_jni_set_java_vm(vm, NULL);
}
EOF
fi

# ------------------------------------------------------------ FFmpeg flavor
cp flavors/default.sh scripts/ffmpeg.sh
sed -i 's/^\(\s*\)--enable-libdav1d \\$/&\n\1--enable-libaribcaption \\/' scripts/ffmpeg.sh
sed -i 's/^\(\s*\)--enable-decoder=movtext \\$/&\n\1--enable-decoder=libaribcaption \\/' scripts/ffmpeg.sh
for flag in '--enable-libaribcaption \' '--enable-decoder=libaribcaption \'; do
  if ! grep -qF -- "$flag" scripts/ffmpeg.sh; then
    echo "failed to add $flag to the FFmpeg flavor" >&2; exit 1
  fi
done

# ------------------------------------------------------------ build
for arch in $ARCHS; do
  if [ "${TMHB_VERIFY_ONLY:-0}" = 1 ]; then
    break
  elif [ -n "${TMHB_ONLY:-}" ]; then
    ./build.sh --arch "$arch" -n "$TMHB_ONLY"
  else
    ./build.sh --arch "$arch"
  fi
done

# ------------------------------------------------------------ verify + package
. ./include/depinfo.sh
TC="$BS/sdk/android-sdk-linux/ndk/$v_ndk/toolchains/llvm/prebuilt/linux-x86_64/bin"
OUT="$WORK/artifacts"
STOCK="$WORK/stock-v1.1.7"
mkdir -p "$OUT" "$STOCK"
rm -f "$OUT"/default-*.jar "$OUT/md5.txt"
fail=0
for arch in $ARCHS; do
  abi=$(abi_of "$arch")
  so="$BS/prefix/$abi/lib/libmpv.so"
  echo "=== $abi"
  # The section 68 lesson (README): check the generated component table,
  # not the configure summary.
  grep -E '^#define CONFIG_(LIBARIBCAPTION_DECODER|MPEGTS_DEMUXER|MPEG2VIDEO_DECODER|H264_DECODER|AAC_DECODER|HTTP_PROTOCOL) ' \
    "deps/ffmpeg/_build$(suffix_of "$arch")/config_components.h" || true
  if ! grep -q '^#define CONFIG_LIBARIBCAPTION_DECODER 1' \
      "deps/ffmpeg/_build$(suffix_of "$arch")/config_components.h"; then
    echo "ERROR: $abi FFmpeg has no libaribcaption decoder"; fail=1
  fi
  # Outputs are captured first: under pipefail, "cmd | grep -q" reports
  # failure whenever grep exits early and cmd dies of SIGPIPE.
  dyn=$("$TC/llvm-readelf" -d "$so")
  exports=$("$TC/llvm-nm" -D --defined-only "$so")
  strs=$(strings "$so")
  if grep -q 'libc++_shared' <<<"$dyn"; then
    echo "ERROR: $abi libmpv.so needs libc++_shared.so (not shipped)"; fail=1
  fi
  if ! grep -qw mpv_lavc_set_java_vm <<<"$exports"; then
    echo "ERROR: $abi libmpv.so does not export mpv_lavc_set_java_vm"; fail=1
  fi
  # The decoder's registered name. (FFmpeg's configuration string is
  # dropped by the static link's section GC, so it cannot be checked.)
  if ! grep -qx 'libaribcaption' <<<"$strs"; then
    echo "ERROR: $abi libmpv.so has no libaribcaption decoder name"; fail=1
  fi
  grep NEEDED <<<"$dyn" || true
  grep -w mpv_lavc_set_java_vm <<<"$exports" || true

  [ -f "$STOCK/default-$abi.jar" ] || wget -q -O "$STOCK/default-$abi.jar" "$STOCK_JAR_BASE/default-$abi.jar"
  pkg="$WORK/pkg/$abi"
  rm -rf "$pkg"
  mkdir -p "$pkg/lib/$abi"
  cp "$so" "$pkg/lib/$abi/libmpv.so"
  "$TC/llvm-strip" --strip-all "$pkg/lib/$abi/libmpv.so"
  unzip -q -o "$STOCK/default-$abi.jar" "lib/$abi/libmediakitandroidhelper.so" -d "$pkg"
  (cd "$pkg" && zip -q -r "$OUT/default-$abi.jar" "lib/$abi")
done
[ "$fail" = 0 ] || { echo "verification failed, see ERROR lines above"; exit 1; }
(cd "$OUT" && md5sum default-*.jar | tee md5.txt)
echo "ANDROID-ARIBCAPTION BUILD DONE: $OUT"
