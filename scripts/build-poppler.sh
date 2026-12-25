#!/bin/sh
# Builds pdftotext and pdfinfo, static, with everything optional switched off.
# Usage: build-poppler.sh <versions.env> <source-dir>
set -eu

. "$1"
src=$2
jobs=${JOBS:-8}
prefix=/opt/opwerm-pdftotext

mkdir -p /build /out/bin
cd /build
tar -xf "$src/poppler-$POPPLER_VERSION.tar.xz"
tar -xf "$src/poppler-data-$POPPLER_DATA_VERSION.tar.gz"

# poppler-data goes under the prefix that is compiled into the binaries.
cmake -G Ninja -S "poppler-data-$POPPLER_DATA_VERSION" -B data -DCMAKE_INSTALL_PREFIX="$prefix"
DESTDIR=/out/data cmake --install data

export PKG_CONFIG_LIBDIR=/deps/lib/pkgconfig
cmake -G Ninja -S "poppler-$POPPLER_VERSION" -B poppler \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$prefix" \
	-DCMAKE_PREFIX_PATH=/deps \
	-DCMAKE_FIND_LIBRARY_SUFFIXES=.a \
	-DCMAKE_POSITION_INDEPENDENT_CODE=ON \
	-DCMAKE_CXX_STANDARD_LIBRARIES=/deps/lib/libbrotlicommon.a \
	-DBUILD_SHARED_LIBS=OFF \
	-DENABLE_UTILS=ON \
	-DENABLE_BROTLI=ON \
	-DENABLE_BOOST=OFF \
	-DENABLE_CPP=OFF \
	-DENABLE_GLIB=OFF \
	-DENABLE_GOBJECT_INTROSPECTION=OFF \
	-DENABLE_GTK_DOC=OFF \
	-DENABLE_QT5=OFF \
	-DENABLE_QT6=OFF \
	-DENABLE_LIBOPENJPEG=OFF \
	-DENABLE_LIBJPEG=OFF \
	-DENABLE_LCMS=OFF \
	-DENABLE_LIBCURL=OFF \
	-DENABLE_LIBTIFF=OFF \
	-DENABLE_NSS3=OFF \
	-DENABLE_GPGME=OFF \
	-DENABLE_HARFBUZZ=OFF \
	-DENABLE_ZLIB_UNCOMPRESS=OFF \
	-DENABLE_UNSTABLE_API_ABI_HEADERS=OFF \
	-DFONT_CONFIGURATION=generic \
	-DBUILD_MANUAL_TESTS=OFF \
	-DBUILD_GTK_TESTS=OFF \
	-DBUILD_QT5_TESTS=OFF \
	-DBUILD_QT6_TESTS=OFF \
	-DBUILD_CPP_TESTS=OFF \
	-DRUN_GPERF_IF_PRESENT=OFF \
	-DCMAKE_DISABLE_FIND_PACKAGE_PNG=ON \
	-DCMAKE_DISABLE_FIND_PACKAGE_Cairo=ON
cmake --build poppler -j "$jobs" --target pdftotext pdfinfo

for bin in pdftotext pdfinfo; do
	cp "poppler/utils/$bin" /out/bin/
	strip --strip-all "/out/bin/$bin"
done
