#!/bin/sh
# Writes a CycloneDX SBOM of what is linked into the binaries, from versions.env.
# Usage: sbom.sh <./versions.env> <release> <arch> [unix-time]  > sbom.cdx.json
set -eu

. "$1"
release=$2
arch=$3
now=$(date -u -d "@${4:-0}" +%Y-%m-%dT%H:%M:%SZ)

# component <name> <version> <license-expression> <cpe-vendor:product> <source-sha256>
component() {
	printf '    {"type":"library","bom-ref":"%s","name":"%s","version":"%s",\n' "$1" "$1" "$2"
	printf '     "licenses":[{"expression":"%s"}],\n' "$3"
	printf '     "cpe":"cpe:2.3:a:%s:%s:*:*:*:*:*:*:*",\n' "$4" "$2"
	printf '     "purl":"pkg:generic/%s@%s"' "$1" "$2"
	if [ -n "${5:-}" ]; then
		printf ',\n     "hashes":[{"alg":"SHA-256","content":"%s"}]' "$5"
	fi
	printf '}'
}

cat <<EOF
{
  "bomFormat": "CycloneDX",
  "specVersion": "1.5",
  "version": 1,
  "metadata": {
    "timestamp": "$now",
    "component": {"type":"application","name":"opwerm-pdftotext","version":"$release",
      "licenses":[{"expression":"GPL-2.0-only OR GPL-3.0-only"}],
      "properties":[{"name":"arch","value":"$arch"}]}
  },
  "components": [
EOF
component poppler "$POPPLER_VERSION" "GPL-2.0-only OR GPL-3.0-only" freedesktop:poppler "$POPPLER_SHA256"
echo ,
component poppler-data "$POPPLER_DATA_VERSION" "BSD-3-Clause AND (GPL-2.0-only OR GPL-3.0-only)" freedesktop:poppler-data "$POPPLER_DATA_SHA256"
echo ,
component zlib "$ZLIB_VERSION" Zlib zlib:zlib "$ZLIB_SHA256"
echo ,
component brotli "$BROTLI_VERSION" MIT google:brotli "$BROTLI_SHA256"
echo ,
component freetype "$FREETYPE_VERSION" "FTL OR GPL-2.0-or-later" freetype:freetype "$FREETYPE_SHA256"
echo ,
component musl "${MUSL_APK%-r*}" MIT musl-libc:musl
echo ,
component gcc "${GCC_APK%-r*}" "GPL-3.0-or-later WITH GCC-exception-3.1" gnu:gcc
echo ,
component fortify-headers "${FORTIFY_APK%-r*}" 0BSD jvoisin:fortify-headers
printf '\n  ]\n}\n'
