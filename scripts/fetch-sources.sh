#!/bin/sh
# Downloads the complete corresponding source into a directory and verifies it.
# Runs inside the Alpine builder. Usage: fetch-sources.sh <versions.env> <out-dir>
set -eu

. "$1"
out=$2
work=$(mktemp -d)
mkdir -p "$out"

# A busy server answers 503 for a minute or two: wait 5, 20, 45 and 80 seconds, then give up.
tries="1 2 3 4 5"
pause() {
	[ "$1" = 5 ] || sleep $((5 * $1 * $1))
}

# get <file> <sha256> <url> [mirror...]
get() {
	file=$1
	sum=$2
	shift 2
	for url in "$@"; do
		for try in $tries; do
			if wget -q -T 60 -O "$out/$file" "$url"; then
				if echo "$sum  $out/$file" | sha256sum -c -s; then
					echo "ok: $file from $url"
					return 0
				fi
				echo "WRONG CHECKSUM: $file from $url" >&2
				break
			fi
			echo "download failed (try $try): $url" >&2
			pause "$try"
		done
		rm -f "$out/$file"
	done
	echo "cannot get $file" >&2
	return 1
}

distfiles="https://distfiles.alpinelinux.org/distfiles/$ALPINE_BRANCH"

get "poppler-$POPPLER_VERSION.tar.xz" "$POPPLER_SHA256" \
	"https://poppler.freedesktop.org/poppler-$POPPLER_VERSION.tar.xz"
get "poppler-data-$POPPLER_DATA_VERSION.tar.gz" "$POPPLER_DATA_SHA256" \
	"https://poppler.freedesktop.org/poppler-data-$POPPLER_DATA_VERSION.tar.gz"
get "zlib-$ZLIB_VERSION.tar.xz" "$ZLIB_SHA256" \
	"https://zlib.net/zlib-$ZLIB_VERSION.tar.xz" \
	"https://zlib.net/fossils/zlib-$ZLIB_VERSION.tar.xz" \
	"https://github.com/madler/zlib/releases/download/v$ZLIB_VERSION/zlib-$ZLIB_VERSION.tar.xz"
get "brotli-$BROTLI_VERSION.tar.gz" "$BROTLI_SHA256" \
	"https://github.com/google/brotli/archive/refs/tags/v$BROTLI_VERSION.tar.gz"
get "freetype-$FREETYPE_VERSION.tar.xz" "$FREETYPE_SHA256" \
	"https://download.savannah.gnu.org/releases/freetype/freetype-$FREETYPE_VERSION.tar.xz" \
	"https://downloads.sourceforge.net/project/freetype/freetype2/$FREETYPE_VERSION/freetype-$FREETYPE_VERSION.tar.xz"

# fetch <file> <url>, for files that are checked by the caller
fetch() {
	for try in $tries; do
		wget -q -T 60 -O "$1" "$2" && return 0
		echo "download failed (try $try): $2" >&2
		pause "$try"
	done
	return 1
}

# Toolchain runtime: the Alpine recipe (APKBUILD and patches) and the upstream tarball.
# alpine <name> <apk-version> <commit> <apkbuild-sha256> [mirror-base-of-the-tarball...]
alpine() {
	name=$1
	version=$2
	commit=$3
	sum=$4
	shift 4
	# From Alpine's own mirror on GitHub: its GitLab refuses GitHub's runners.
	# The pinned APKBUILD holds the checksum of every other file.
	mirror="https://raw.githubusercontent.com/alpinelinux/aports/$commit/main/$name"
	rm -rf "$work/recipe"
	mkdir -p "$work/recipe/$name"
	dir=$work/recipe/$name
	fetch "$dir/APKBUILD" "$mirror/APKBUILD"
	echo "$sum  $dir/APKBUILD" | sha256sum -c -s || {
		echo "APKBUILD of $name at $commit does not match versions.env" >&2
		exit 1
	}
	sed -n '/^sha512sums="/,/^"/p' "$dir/APKBUILD" | grep '  ' >"$work/sums"
	while read -r hash file; do
		# Patches and small files lie beside the recipe; only tarballs come from elsewhere.
		case "$file" in
		*.tar.*) ;;
		*)
			fetch "$dir/$file" "$mirror/$file"
			echo "$hash  $dir/$file" | sha512sum -c -s || {
				echo "WRONG CHECKSUM: $file of $name" >&2
				exit 1
			}
			continue
			;;
		esac
		# A tarball that the recipe downloads: take it from upstream or Alpine's mirror.
		ok=
		for base in "$@" "$distfiles"; do
			for try in 1 2; do
				if wget -q -T 300 -O "$out/$file" "$base/$file" &&
					echo "$hash  $out/$file" | sha512sum -c -s; then
					echo "ok: $file from $base"
					ok=1
					break 2
				fi
				echo "download failed (try $try): $base/$file" >&2
				rm -f "$out/$file"
				sleep 5
			done
		done
		[ -n "$ok" ] || {
			echo "cannot get $file" >&2
			exit 1
		}
	done <"$work/sums"
	tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -C "$work/recipe" -cf - "$name" |
		gzip -n >"$out/alpine-recipe-$name-$version.tar.gz"
}

alpine musl "$MUSL_APK" "$MUSL_APORTS_COMMIT" "$MUSL_APKBUILD_SHA256" \
	"https://musl.libc.org/releases"
alpine gcc "$GCC_APK" "$GCC_APORTS_COMMIT" "$GCC_APKBUILD_SHA256" \
	"https://ftpmirror.gnu.org/gcc/gcc-${GCC_APK%-r*}" \
	"https://ftp.gnu.org/gnu/gcc/gcc-${GCC_APK%-r*}"
# Alpine's mirror only: upstream's tag archive has another file name in its URL.
alpine fortify-headers "$FORTIFY_APK" "$FORTIFY_APORTS_COMMIT" "$FORTIFY_APKBUILD_SHA256"

rm -rf "$work"
ls -l "$out"
