#!/bin/sh
# Puts the files of a release into one directory.
# Usage: assemble.sh <release> <out-dir> <dist-amd64> <dist-arm64> <dist-source>
# The three inputs are what the CI jobs kept (see .github/workflows/ci.yaml).
set -eu

release=$1
out=$2
mkdir -p "$out"
for d in "$3" "$4"; do
	cp "$d"/release/* "$out/"
done
cp "$5"/source/* "$out/"
# The build recipe of this release.
git archive --format=tar.gz --prefix="poppler-image-$release/" \
	-o "$out/build-recipe-$release.tar.gz" HEAD
(cd "$out" && sha256sum -- * >../SHA256SUMS && mv ../SHA256SUMS .)
ls -l "$out"
