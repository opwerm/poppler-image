# poppler-image

`pdftotext` from [Poppler](https://poppler.freedesktop.org/), built from source as one
static binary, with as little in it as text extraction needs. For amd64 and arm64.

It is made for programs that run `pdftotext` on PDF files they do not trust.

## Use it

Run it. It needs no network, no writable file system and no privileges:

```sh
docker run --rm --read-only --network none --cap-drop ALL \
  --security-opt no-new-privileges --memory 256m -v "$PWD:/pdf:ro" \
  ghcr.io/opwerm/poppler-image:v26.12.0-r1 /pdf/in.pdf -
```

Put it in your own image. Copy both lines: the second holds the CJK data and the licences.

```dockerfile
COPY --from=ghcr.io/opwerm/poppler-image:v26.12.0-r1 /usr/local/bin/pdftotext /usr/local/bin/pdftotext
COPY --from=ghcr.io/opwerm/poppler-image:v26.12.0-r1 /opt/opwerm-pdftotext/ /opt/opwerm-pdftotext/
```

Pin the digest (`@sha256:…`) for anything that matters. There is no `latest` tag:
`v26.12.0-r1` never changes; `26.12.0` moves to the newest rebuild of that version.

Packages: each release has `.deb`, `.rpm` and `.tar.zst` files. They hold `pdftotext` and
`pdfinfo`, install to `/opt/opwerm-pdftotext/` and do not touch your distribution's
`poppler-utils`. The packages carry no package signature: check the attestation (below),
then tell the tool to accept them, for example `rpm -i --nosignature` or
`dnf install --nogpgcheck`.

The data directory is compiled in, so unpack the archive in `/opt`:

```sh
tar --zstd -xf opwerm-pdftotext-26.12.0-r1-linux-amd64.tar.zst -C /opt
/opt/opwerm-pdftotext/bin/pdftotext in.pdf -
```

## Verify a release

The image, and every file of a release, carry a GitHub build provenance attestation.

```sh
gh attestation verify oci://ghcr.io/opwerm/poppler-image:v26.12.0-r1 --repo opwerm/poppler-image

gh release download v26.12.0-r1 --repo opwerm/poppler-image
sha256sum -c SHA256SUMS
gh attestation verify opwerm-pdftotext-26.12.0-r1-linux-amd64.deb --repo opwerm/poppler-image
```

## Where the source comes from

Poppler and `poppler-data` are the upstream release archives, pinned by SHA-256 in
[`versions.env`](versions.env). Their signatures were checked when they were pinned, with
the release key that the Poppler front page names,
`CA262C6C83DE4D2FB28A332A3A6A4DB839EAA6D7`. zlib, FreeType, musl and GCC were checked the
same way; the key of each is in `versions.env`. Brotli publishes no signature, so only its
checksum is pinned. `scripts/verify-upstream.sh` repeats all of it.

No patches are applied to Poppler, poppler-data, zlib, Brotli or FreeType. The C and C++
runtime is different: it is [Alpine](https://alpinelinux.org/)'s build of musl and GCC,
which has Alpine's patches. Those patches are part of the source of every release.

## Licence and source

The files in this repository are MIT ([`LICENSE`](LICENSE)). The binaries are not.

**The binaries as a whole are GPL-2.0-only OR GPL-3.0-only.** Poppler is often described as
"GPL-2.0-or-later", and the changes made in the Poppler project are. But it grew out of
Xpdf, and `README-XPDF` in the release says Xpdf code is under GPL version 2 or 3, not
"any later version". So we do not claim "or later".

| Component | Version | Licence | Why it is in |
|---|---|---|---|
| Poppler | 26.12.0 | GPL-2.0-only OR GPL-3.0-only (Xpdf parts); Poppler changes GPL-2.0-or-later | `pdftotext`, `pdfinfo` |
| poppler-data | 0.4.12 | GPL-2.0 or GPL-3.0 (Glyph & Cog tables), BSD-3-Clause (Adobe CMaps) | text of CJK files |
| zlib | 1.4 | Zlib | required by Poppler |
| Brotli | 1.2.1 | MIT | `BrotliDecode` streams |
| FreeType | 2.15.0 | FTL OR GPL-2.0-or-later (used here under the GPL) | required by Poppler |
| musl | 1.2.6 (Alpine r7) | MIT | C library |
| GCC: libstdc++, libgcc | 15.2.0 (Alpine r9) | GPL-3.0-or-later with the GCC Runtime Library Exception 3.1 | C++ runtime |
| fortify-headers | 3.0.2 | 0BSD | checked C library calls |

The licence texts are in the image and in every package, under
`/opt/opwerm-pdftotext/share/licenses/`.

**The complete corresponding source** of each release is published twice, because an image
is often copied without the release page:

- as files of the GitHub release: the exact archive of every component in the table, the
  Alpine recipes and patches of the runtime, and this repository at the tag;
- as the image `ghcr.io/opwerm/poppler-image-source`, with the same tag:

```sh
id=$(docker create ghcr.io/opwerm/poppler-image-source:v26.12.0-r1 none)
docker cp "$id:/source" ./source
docker rm "$id"
```

If you pass the image or a binary on, pass the source on too. This is not legal advice.

## What is left out, and what that means

Switched off: the Qt, GLib and C++ interfaces, cairo, NSS, GPGME (so no signatures), curl
(no URLs), Boost, HarfBuzz, TIFF, PNG, LittleCMS, fontconfig, and the decoders for JPEG
(`DCTDecode`) and JPEG 2000 (`JPXDecode`). Only `pdftotext` and `pdfinfo` are built.

- **Images.** `pdftotext` does not decode them, so a page with a JPEG or JPEG 2000 image
  still gives its text. The tests check this for each image filter.
- **Fonts on the system** are not looked up. Text extraction does not need them.
- **CJK.** `poppler-data` is included. Without it, files that use a predefined CMap and have
  no `ToUnicode` table (common in older Japanese, Chinese and Korean PDFs) give **no text at
  all**, without an error. It costs about 13 MB unpacked. Files with `ToUnicode` do not need it.
- **Passwords** given with `-upw` or `-opw` can be seen in the process list.

Hardening: static PIE, full RELRO, no executable stack, stack protector, stack clash
protection, `_FORTIFY_SOURCE=2`, libstdc++ assertions, zeroed stack variables, and
`-fcf-protection` (amd64) or `-mbranch-protection` (arm64). The last one is only partly
effective: the runtime libraries from Alpine are not built with it, so do not count on the
CPU enforcing it.

## How a new version is made

1. Change the version in `versions.env`. Renovate proposes this.
2. Run `scripts/verify-upstream.sh`. It checks the signatures and prints the new checksums,
   and for the Alpine packages the version, aports commit and APKBUILD checksum. Renovate
   cannot compute these, so a person copies them into `versions.env`. A build with a wrong
   or old checksum fails.
3. Update the versions in the table above and in the examples.
4. Merge, then tag `v<poppler version>-r1` on `master`; `-r2`, `-r3`, … are rebuilds of the
   same Poppler. The tag makes the release.

A published tag is never changed. If a release run stops halfway, run its failed jobs
again; if it says that a registry tag holds other content, make the next `-r` instead.

Build and test on your own machine (Docker with buildx and a `docker-container` builder):

```sh
sh scripts/build.sh
python3 -B scripts/test.py opwerm-pdftotext:test v26.12.0-r0 dist/release
```
