#!/bin/bash -e
# libaribcaption (static) for one Android ABI. Called by upstream
# buildscripts/build.sh from deps/libaribcaption, like the other
# scripts/<dep>.sh. Copied there by tool/libmpv/android-aribcaption/build.sh.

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

abi=$(basename "$prefix_dir")
ndk_root="$DIR/sdk/android-sdk-linux/ndk/$v_ndk"

# The NDK toolchain file picks the compilers; build.sh's CC/CXX/AS are
# for the autotools/FFmpeg stages.
unset CC CXX AS

# FreeType comes from this prefix (built for libass), named explicitly
# so CMake neither picks the host's nor falls back to the embedded copy:
# a second static FreeType in libmpv.so would clash with libass's.
cmake -S . -B $build -G Ninja \
	-DCMAKE_TOOLCHAIN_FILE="$ndk_root/build/cmake/android.toolchain.cmake" \
	-DANDROID_ABI=$abi \
	-DANDROID_PLATFORM=android-21 \
	-DANDROID_STL=c++_static \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX=/usr/local \
	-DCMAKE_INSTALL_LIBDIR=lib \
	-DCMAKE_POSITION_INDEPENDENT_CODE=ON \
	-DARIBCC_SHARED_LIBRARY=OFF \
	-DARIBCC_BUILD_TESTS=OFF \
	-DARIBCC_USE_FREETYPE=ON \
	-DARIBCC_USE_EMBEDDED_FREETYPE=OFF \
	-DFREETYPE_LIBRARY="$prefix_dir/lib/libfreetype.a" \
	-DFREETYPE_INCLUDE_DIR_ft2build="$prefix_dir/include/freetype2" \
	-DFREETYPE_INCLUDE_DIR_freetype2="$prefix_dir/include/freetype2"

ninja -C $build -j$cores
DESTDIR="$prefix_dir" ninja -C $build install

# The generated .pc lists the compiler's implicit C++ libraries, which
# with the NDK can include a bare -lc++; at the final shared link that
# resolves to libc++.so -> libc++_shared.so, which the app does not
# ship. Pin the static C++ runtime instead.
pc="$prefix_dir/lib/pkgconfig/libaribcaption.pc"
sed -i 's|^Libs:.*|Libs: -L${libdir} -laribcaption -lc++_static -lc++abi -lm|' "$pc"
grep -q 'Requires:.*freetype2' "$pc" || sed -i 's|^Requires:.*|Requires: freetype2|' "$pc"
cat "$pc"
