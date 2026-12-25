#!/bin/sh
# Builds everything for this machine's architecture into dist/.
# Usage: scripts/build.sh [release]      release is like v26.12.0-r1
# Environment: BUILDER (a buildx builder of type docker-container), JOBS,
# ARCH (another architecture than this machine's, under emulation).
set -eu

cd "$(dirname "$0")/.."
. ./versions.env
release=${1:-v$POPPLER_VERSION-r0}
arch=${ARCH:-$(uname -m | sed -e 's/x86_64/amd64/' -e 's/aarch64/arm64/')}
revision=$(git rev-parse HEAD 2>/dev/null || echo unknown)
SOURCE_DATE_EPOCH=$(git log -1 --format=%ct 2>/dev/null || echo 0)
export SOURCE_DATE_EPOCH

build() {
	docker buildx build ${BUILDER:+--builder "$BUILDER"} \
		--platform "linux/$arch" --provenance=false --sbom=false \
		--build-arg RELEASE="$release" --build-arg REVISION="$revision" \
		--build-arg SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" \
		--build-arg JOBS="${JOBS:-8}" "$@" .
}

rm -rf dist
mkdir -p dist/release dist/source
build --target dist --output type=local,dest=dist/release
build --target source-files --output type=local,dest=dist/source
# The images: loaded for the tests, and as OCI archives for the release to push.
build --target image --load -t opwerm-pdftotext:test
build --target image --output "type=oci,dest=dist/image-$arch.oci.tar,rewrite-timestamp=true"
build --target source --output "type=oci,dest=dist/source-$arch.oci.tar,rewrite-timestamp=true"
ls -l dist dist/release dist/source
