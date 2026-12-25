#!/bin/sh
# For a person who changes versions.env. Downloads the upstream archives of the versions
# written there, checks the signatures with the keys named there, and prints the SHA-256
# to put there. Then prints the Alpine packages of the base image of the Dockerfile.
# Needs curl, gpg and docker.
set -eu

cd "$(dirname "$0")/.."
. ./versions.env
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GNUPGHOME="$work/gnupg"
mkdir -m 700 "$GNUPGHOME"
bad=0

fetch() {
	curl -fsSL --retry 3 --connect-timeout 30 -o "$work/$1" "$2"
}

# verify <key-fingerprint> <url> <signature-url>
verify() {
	file=${2##*/}
	if ! fetch "$file" "$2" || ! fetch "$file.sig" "$3"; then
		echo "CANNOT DOWNLOAD $2"
		bad=1
		return
	fi
	gpg --batch --quiet --keyserver hkps://keyserver.ubuntu.com --recv-keys "$1" 2>/dev/null || true
	# VALIDSIG ends with the fingerprint of the primary key.
	if gpg --batch --status-fd 1 --verify "$work/$file.sig" "$work/$file" 2>/dev/null |
		grep -q "^\[GNUPG:\] VALIDSIG .*$1$"; then
		echo "good signature, $1"
		(cd "$work" && sha256sum "$file")
	else
		echo "BAD OR UNKNOWN SIGNATURE: $file (expected key $1)"
		bad=1
	fi
}

p=https://poppler.freedesktop.org
verify "$POPPLER_KEY" "$p/poppler-$POPPLER_VERSION.tar.xz" "$p/poppler-$POPPLER_VERSION.tar.xz.sig"
d=poppler-data-$POPPLER_DATA_VERSION.tar.gz
verify "$POPPLER_KEY" "$p/$d" "$p/$d.sig"
z=https://zlib.net/zlib-$ZLIB_VERSION.tar.xz
verify "$ZLIB_KEY" "$z" "$z.asc"
f=https://download.savannah.gnu.org/releases/freetype/freetype-$FREETYPE_VERSION.tar.xz
verify "$FREETYPE_KEY" "$f" "$f.sig"
m=https://musl.libc.org/releases/musl-${MUSL_APK%-r*}.tar.gz
verify "$MUSL_KEY" "$m" "$m.asc"
g=https://ftpmirror.gnu.org/gcc/gcc-${GCC_APK%-r*}/gcc-${GCC_APK%-r*}.tar.xz
verify "$GCC_KEY" "$g" "https://ftp.gnu.org/gnu/gcc/gcc-${GCC_APK%-r*}/${g##*/}.sig"

echo "Brotli has no signature:"
fetch "brotli-$BROTLI_VERSION.tar.gz" "https://github.com/google/brotli/archive/refs/tags/v$BROTLI_VERSION.tar.gz"
(cd "$work" && sha256sum "brotli-$BROTLI_VERSION.tar.gz")

echo
echo "Alpine packages of the base image (version, aports commit, SHA-256 of the APKBUILD):"
base=$(sed -n 's/^FROM \(alpine:[^ ]*\) AS base$/\1/p' Dockerfile)
docker run --rm "$base" sh -euc '
	apk add -q gcc musl-dev fortify-headers
	for p in musl-dev gcc fortify-headers; do
		awk -v p="P:$p" "\$0 == p { f = 1 } f && /^V:/ { v = substr(\$0, 3) } f && /^c:/ { print p, v, substr(\$0, 3); exit }" /lib/apk/db/installed
	done
' | while read -r pkg version commit; do
	name=${pkg#P:}
	name=${name%-dev}
	sum=$(curl -fsSL --retry 3 "https://raw.githubusercontent.com/alpinelinux/aports/$commit/main/$name/APKBUILD" | sha256sum)
	echo "$name $version $commit ${sum%% *}"
done

exit "$bad"
