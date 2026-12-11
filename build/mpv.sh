#!/bin/bash -e
# mpv v0.39 for one Android ABI. Replaces upstream's scripts/mpv.sh,
# which passes -Dlibplacebo=disabled (removed in mpv 0.38, where
# libplacebo became mandatory). Otherwise the same options as upstream.
# Copied by tool/libmpv/android-aribcaption/build.sh.

. ../../include/depinfo.sh
. ../../include/path.sh

build=_build$ndk_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf $build
	exit 0
else
	exit 255
fi

unset CC CXX # meson wants these unset

# Keep the statically linked C++ runtime (libaribcaption, libplacebo)
# private to libmpv.so instead of exporting it.
export LDFLAGS="$LDFLAGS -Wl,--exclude-libs,libc++_static.a -Wl,--exclude-libs,libc++abi.a"

meson setup $build --cross-file "$prefix_dir"/crossfile.txt \
	--prefer-static \
	--default-library shared \
	-Dgpl=false \
	-Dlibmpv=true \
	-Dlua=disabled \
	-Dcplayer=false \
	-Diconv=disabled \
	-Dvulkan=disabled \
	-Dmanpage-build=disabled

ninja -C $build -j$cores
DESTDIR="$prefix_dir" ninja -C $build install

ln -sf "$prefix_dir"/lib/libmpv.so "$native_dir"
