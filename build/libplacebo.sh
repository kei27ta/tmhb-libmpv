#!/bin/bash -e
# libplacebo (static, OpenGL only) for one Android ABI; mpv >= 0.38
# requires it. Modelled on mpv-android's buildscripts/scripts/libplacebo.sh
# (tag 2024-11-16). Copied into upstream buildscripts/scripts/ by
# tool/libmpv/android-aribcaption/build.sh.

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

# Same feature set as the Linux bundle (tool/libmpv/linux): the app only
# reaches libplacebo's OpenGL backend through mpv's render API.
meson setup $build --cross-file "$prefix_dir"/crossfile.txt \
	-Dvulkan=disabled -Dshaderc=disabled -Dglslang=disabled \
	-Dlcms=disabled -Dd3d11=disabled -Dxxhash=disabled \
	-Dunwind=disabled -Ddemos=false -Dtests=false -Dbench=false \
	-Dopengl=enabled

ninja -C $build -j$cores
DESTDIR="$prefix_dir" ninja -C $build install

# libplacebo has C++ sources; static consumers need the C++ runtime.
# mpv-android appends -lc++ here; the static runtime is named instead
# for the reason given in libaribcaption.sh.
sed -i '/^Libs:/ s|$| -lc++_static -lc++abi|' "$prefix_dir/lib/pkgconfig/libplacebo.pc"
