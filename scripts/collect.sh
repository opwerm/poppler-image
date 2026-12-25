#!/bin/sh
# Puts the binaries, data, licences and notice into /out/root (tree for the archive and
# the packages) and /out/image (tree of the image).
# Usage: collect.sh <versions.env> <source-dir> <release>
set -eu

. "$1"
src=$2
release=$3
recipe=$(dirname "$1")
prefix=opt/opwerm-pdftotext
lic=/out/root/$prefix/share/licenses

mkdir -p "$lic" /out/root/$prefix/bin /tmp/lic
cp /out/bin/pdftotext /out/bin/pdfinfo /out/root/$prefix/bin/
cp -a /out/data/$prefix/share/poppler /out/root/$prefix/share/

# put <component> <file>...
put() {
	c=$1
	shift
	mkdir -p "$lic/$c"
	cp "$@" "$lic/$c/"
}
cd /build
put poppler poppler-"$POPPLER_VERSION"/COPYING poppler-"$POPPLER_VERSION"/COPYING3 \
	poppler-"$POPPLER_VERSION"/README-XPDF poppler-"$POPPLER_VERSION"/README.md \
	poppler-"$POPPLER_VERSION"/AUTHORS
# README-XPDF asks to pass the manual pages on with the binaries, too.
put poppler poppler-"$POPPLER_VERSION"/utils/pdftotext.1 poppler-"$POPPLER_VERSION"/utils/pdfinfo.1
put poppler-data poppler-data-"$POPPLER_DATA_VERSION"/COPYING*
put zlib zlib-"$ZLIB_VERSION"/LICENSE
put brotli brotli-"$BROTLI_VERSION"/LICENSE
put freetype freetype-"$FREETYPE_VERSION"/LICENSE.TXT freetype-"$FREETYPE_VERSION"/docs/FTL.TXT \
	freetype-"$FREETYPE_VERSION"/docs/GPLv2.TXT

cd /tmp/lic
tar -xzf "$src/musl-${MUSL_APK%-r*}.tar.gz"
put musl musl-"${MUSL_APK%-r*}"/COPYRIGHT
g=gcc-${GCC_APK%-r*}
tar -xJf "$src/$g.tar.xz" "$g/COPYING3" "$g/COPYING.RUNTIME"
put gcc "$g/COPYING3" "$g/COPYING.RUNTIME"
tar -xzf "$src/fortify-headers-${FORTIFY_APK%-r*}.tar.gz"
put fortify-headers fortify-headers-"${FORTIFY_APK%-r*}"/LICENSE

sed -e "s/@RELEASE@/$release/g" "$recipe/NOTICE.in" >/out/root/$prefix/share/licenses/NOTICE

mkdir -p /out/image/usr/local/bin /out/image/$prefix
cp /out/bin/pdftotext /out/image/usr/local/bin/
cp -a /out/root/$prefix/share /out/image/$prefix/

find /out/root /out/image -type d -exec chmod 0755 {} +
find /out/root /out/image -type f -exec chmod 0644 {} +
chmod 0755 /out/root/$prefix/bin/* /out/image/usr/local/bin/pdftotext
