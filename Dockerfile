# Targets:
#   image        FROM scratch: pdftotext, its data and licences (the default)
#   dist         tar.zst, .deb, .rpm, SBOM of one architecture
#   source       the complete corresponding source, as an image
#   source-files the same, as files for a release
# Build with scripts/build.sh.

FROM alpine:3.25.1@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS base
SHELL ["/bin/sh", "-euc"]

# The source of everything that ends up in the binaries, downloaded and verified.
# It does not depend on the architecture.
FROM base AS sources
RUN apk add --no-cache tar ca-certificates
COPY versions.env /recipe/versions.env
COPY scripts/fetch-sources.sh /recipe/
RUN sh /recipe/fetch-sources.sh /recipe/versions.env /src

FROM base AS build
ARG TARGETARCH
ARG JOBS=8
ARG RELEASE=dev
ARG SOURCE_DATE_EPOCH=0
COPY versions.env /recipe/versions.env
# The runtime libraries are pinned, the build tools are not: they are not linked in.
RUN . /recipe/versions.env; \
	apk add --no-cache \
		"gcc=$GCC_APK" "g++=$GCC_APK" "libstdc++-dev=$GCC_APK" "libgcc=$GCC_APK" \
		"musl=$MUSL_APK" "musl-dev=$MUSL_APK" "fortify-headers=$FORTIFY_APK" \
		binutils make cmake samurai pkgconf linux-headers zstd tar xz; \
	for p in "musl-dev $MUSL_APORTS_COMMIT" "libstdc++-dev $GCC_APORTS_COMMIT" "fortify-headers $FORTIFY_APORTS_COMMIT"; do \
		set -- $p; \
		got=$(awk -v p="P:$1" '$0 == p { f = 1 } f && /^c:/ { print substr($0, 3); exit }' /lib/apk/db/installed); \
		[ "$got" = "$2" ] || { echo "$1 was built from aports $got, versions.env says $2" >&2; exit 1; }; \
	done
COPY --from=sources /src /src
COPY scripts/build-deps.sh scripts/build-poppler.sh scripts/collect.sh scripts/sbom.sh /recipe/
COPY packaging/NOTICE.in /recipe/

# Hardening: PIE (-static-pie), stack protector, stack clash protection, fortify,
# libstdc++ assertions, zeroed stack variables, full RELRO, no executable stack, and the
# control-flow protection the CPU offers (IBT/SHSTK on x86-64, BTI/PAC on arm64).
RUN case "$TARGETARCH" in \
		amd64) cf=-fcf-protection=full ;; \
		arm64) cf=-mbranch-protection=standard ;; \
		*) echo "unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
	esac; \
	export CFLAGS="-O2 -fPIE -fstack-protector-strong -fstack-clash-protection -D_FORTIFY_SOURCE=2 -ftrivial-auto-var-init=zero $cf -ffunction-sections -fdata-sections -ffile-prefix-map=/build=. -isystem /deps/include"; \
	export CXXFLAGS="$CFLAGS -D_GLIBCXX_ASSERTIONS"; \
	export LDFLAGS="-static-pie -Wl,-z,relro,-z,now,-z,noexecstack,-z,separate-code -Wl,--gc-sections"; \
	export JOBS; \
	sh /recipe/build-deps.sh /recipe/versions.env /src; \
	sh /recipe/build-poppler.sh /recipe/versions.env /src

RUN sh /recipe/collect.sh /recipe/versions.env /src "$RELEASE"; \
	sh /recipe/sbom.sh /recipe/versions.env "$RELEASE" "$TARGETARCH" "$SOURCE_DATE_EPOCH" >"/out/sbom.cdx.json"; \
	cp /out/sbom.cdx.json /out/root/opt/opwerm-pdftotext/share/sbom.cdx.json; \
	base="opwerm-pdftotext-${RELEASE#v}-linux-$TARGETARCH"; \
	mkdir -p /out/dist; \
	tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner \
		-C /out/root/opt -cf - opwerm-pdftotext | zstd -19 -q -o "/out/dist/$base.tar.zst"; \
	cp /out/sbom.cdx.json "/out/dist/$base.cdx.json"

FROM goreleaser/nfpm:v2.49.2@sha256:e99e1949b642d2062086ad5d26e83259ff063ee5e05d7dfec2d031af6d3e9c61 AS package
ARG TARGETARCH
ARG RELEASE=dev
ARG SOURCE_DATE_EPOCH=0
COPY --from=build /out /out
COPY packaging/nfpm.yaml /recipe/
USER 0
# v26.12.0-r1 gives version 26.12.0, release 1. Anything else is a development build.
RUN ["/bin/sh", "-euc", "v=${RELEASE#v}; NFPM_VERSION=${v%-r*}; NFPM_RELEASE=${v##*-r}; [ \"$v\" != \"$NFPM_VERSION\" ] || { NFPM_VERSION=0.0.0; NFPM_RELEASE=0; }; export NFPM_VERSION NFPM_RELEASE NFPM_ARCH=$TARGETARCH; for p in deb rpm; do nfpm package -f /recipe/nfpm.yaml -p $p -t /out/dist/opwerm-pdftotext-$v-linux-$TARGETARCH.$p; done"]

FROM scratch AS dist
COPY --from=package /out/dist/ /

FROM scratch AS source-files
COPY --from=sources /src/ /

FROM scratch AS source
LABEL org.opencontainers.image.source="https://github.com/opwerm/poppler-image" \
	org.opencontainers.image.description="Complete corresponding source of ghcr.io/opwerm/poppler-image" \
	org.opencontainers.image.licenses="GPL-2.0-only OR GPL-3.0-only"
COPY --from=sources /src/ /source/
# The build recipe: this repository (see .dockerignore).
COPY . /source/recipe/

FROM scratch AS image
ARG RELEASE=dev
ARG REVISION=unknown
LABEL org.opencontainers.image.source="https://github.com/opwerm/poppler-image" \
	org.opencontainers.image.description="pdftotext from Poppler, static. Source: ghcr.io/opwerm/poppler-image-source, same tag" \
	org.opencontainers.image.licenses="GPL-2.0-only OR GPL-3.0-only" \
	org.opencontainers.image.version="$RELEASE" \
	org.opencontainers.image.revision="$REVISION"
COPY --from=build /out/image/ /
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/pdftotext"]
