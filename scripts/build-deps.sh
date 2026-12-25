#!/bin/sh
# Builds zlib, Brotli and FreeType as static libraries into /deps.
# Usage: build-deps.sh <versions.env> <source-dir>
set -eu

. "$1"
src=$2
jobs=${JOBS:-8}
mkdir -p /build /deps
cd /build

tar -xf "$src/zlib-$ZLIB_VERSION.tar.xz"
(cd "zlib-$ZLIB_VERSION" && ./configure --static --prefix=/deps && make -j"$jobs" && make install)

tar -xf "$src/brotli-$BROTLI_VERSION.tar.gz"
cmake -G Ninja -S "brotli-$BROTLI_VERSION" -B brotli \
	-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/deps -DCMAKE_INSTALL_LIBDIR=lib \
	-DBUILD_SHARED_LIBS=OFF -DBROTLI_BUILD_TOOLS=OFF -DBROTLI_DISABLE_TESTS=ON
cmake --build brotli -j "$jobs"
cmake --install brotli

# Only zlib: no bzip2, no PNG, no HarfBuzz, no Brotli (that one is for WOFF2 web fonts).
tar -xf "$src/freetype-$FREETYPE_VERSION.tar.xz"
cmake -G Ninja -S "freetype-$FREETYPE_VERSION" -B freetype \
	-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/deps -DCMAKE_INSTALL_LIBDIR=lib \
	-DCMAKE_PREFIX_PATH=/deps -DBUILD_SHARED_LIBS=OFF \
	-DFT_DISABLE_BZIP2=TRUE -DFT_DISABLE_PNG=TRUE -DFT_DISABLE_HARFBUZZ=TRUE \
	-DFT_DISABLE_BROTLI=TRUE -DFT_REQUIRE_ZLIB=TRUE
cmake --build freetype -j "$jobs"
cmake --install freetype
