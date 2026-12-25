#!/bin/sh
# Fails if poppler.freedesktop.org has a newer Poppler than versions.env.
set -eu

cd "$(dirname "$0")/.."
. ./versions.env
newest=$(curl -fsS --retry 3 -m 60 https://poppler.freedesktop.org/ |
	grep -oE 'poppler-[0-9]+\.[0-9]+\.[0-9]+\.tar\.xz' |
	sed -e 's/^poppler-//' -e 's/\.tar\.xz$//' | sort -V | tail -n1)
[ -n "$newest" ] || {
	echo "::error::cannot read the newest version from poppler.freedesktop.org"
	exit 1
}
latest=$(printf '%s\n%s\n' "$POPPLER_VERSION" "$newest" | sort -V | tail -n1)
if [ "$latest" != "$POPPLER_VERSION" ]; then
	echo "::error::Poppler $newest is out; versions.env has $POPPLER_VERSION. See README.md, \"How a new version is made\"."
	exit 1
fi
echo "Poppler $POPPLER_VERSION is the newest."
